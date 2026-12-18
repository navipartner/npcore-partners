codeunit 85154 "NPR Adyen Reconciliation Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _LibraryERM: Codeunit "Library - ERM";
        _LibraryUtility: Codeunit "Library - Utility";
        _LibraryDimension: Codeunit "Library - Dimension";
        _LibraryFeatureFlags: Codeunit "NPR Library - Feature Flags";
        _Assert: Codeunit Assert;
        _AdyenSetup: Record "NPR Adyen Setup";
        _AdyenMerchantSetup: Record "NPR Adyen Merchant Setup";
        _MerchantAccount: Text[80];
        _NetCurrency: Code[10];
        _LCYCode: Code[10];
        _Initialized: Boolean;
        _BatchNumberSeed: Integer;
        _SettledTypeLbl: Label 'Settled', Locked = true;
        _RefundedTypeLbl: Label 'Refunded', Locked = true;
        _CaptureFailedTypeLbl: Label 'CaptureFailed', Locked = true;
        _SettledReversedTypeLbl: Label 'SettledReversed', Locked = true;
        _RefundFailedTypeLbl: Label 'RefundFailed', Locked = true;
        _RefundNotClearedTypeLbl: Label 'RefundNotCleared', Locked = true;
        _FeeTypeLbl: Label 'Fee', Locked = true;
        _ChargebackTypeLbl: Label 'Chargeback', Locked = true;
        _DepositCorrectionTypeLbl: Label 'DepositCorrection', Locked = true;
        _DepositCorrectionReferenceLbl: Label 'Deposit Correction', Locked = true;
        _CompanyAccountLbl: Label 'NPCompanyTestAccount', Locked = true;
        _LocalFileLbl: Label 'Local File Upload', Locked = true;
        _DataSheetLbl: Label 'data', Locked = true;

    #region [Import Process]

    [Test]
    procedure ImportProcess_EFT()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        BatchNumber: Integer;
        PSPReference: Code[16];
        SettledAmount: Decimal;
        FeeAmount: Decimal;
    begin
        // [Scenario] A settlement report with an EFT-style settled transaction + a Fee row is imported into recon lines correctly
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        PSPReference := GenerateUniquePSPReference();
        SettledAmount := 100;
        FeeAmount := 2;

        // [Given] A webhook request whose Report Data blob carries an XLSX 'Settlement details' report
        BuildWebhookRequest(AFRecWebhookRequest, BatchNumber, PSPReference, 'EFT-ORDER-' + Format(BatchNumber), SettledAmount, FeeAmount);

        // [When] Running the report processing entry point
        AdyenRecReportProcess.Run(AFRecWebhookRequest);

        // [Then] One reconciliation header for this batch + merchant exists, status updated by automation
        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.FindFirst();
        ReconciliationHeader.TestField("Document Type", ReconciliationHeader."Document Type"::"Settlement details");

        // [Then] Two reconciliation lines are present: one Settled, one Fee — with the values from the XLSX
        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'Expected exactly two recon lines (Settled + Fee) imported from the EFT scenario report');

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Settled);
        ReconciliationLine.FindFirst();
        ReconciliationLine.TestField("PSP Reference", PSPReference);
        ReconciliationLine.TestField("Amount (TCY)", SettledAmount);
        ReconciliationLine.TestField("Payment Fees (NC)", FeeAmount);
        ReconciliationLine.TestField("Adyen Acc. Currency Code", _NetCurrency);
        ReconciliationLine.TestField("Merchant Account", _MerchantAccount);

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Fee);
        _Assert.IsFalse(ReconciliationLine.IsEmpty(), 'Expected a Fee transaction-type line to be created from the EFT scenario report');
    end;

    [Test]
    procedure ImportProcess_MultiBatchSettlementReport_DeduplicatesWithoutAlreadyExistLog()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        TempExcelBuf: Record "Excel Buffer" temporary;
        TempBlob: Codeunit "Temp Blob";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        BlobOutStr: OutStream;
        BlobInStr: InStream;
        ReportOutStr: OutStream;
        NewDocumentsList: JsonArray;
        BatchA: Integer;
        BatchB: Integer;
        PSP1: Code[16];
        PSP2: Code[16];
        PSP3: Code[16];
        BaselineLogId: Integer;
        FileName: Text;
    begin
        // [Scenario] A Settlement details report containing duplicate rows for batch A and rows for batch B
        // creates exactly two reconciliation documents with all lines and logs no spurious "already exist" error.
        Initialize();
        BatchA := GenerateUniqueBatchNumber();
        BatchB := GenerateUniqueBatchNumber();
        PSP1 := GenerateUniquePSPReference();
        PSP2 := GenerateUniquePSPReference();
        PSP3 := GenerateUniquePSPReference();

        TempExcelBuf.DeleteAll();
        WriteHeaderRow(TempExcelBuf);
        WriteSettledRow(TempExcelBuf, 2, BatchA, PSP1, 'MULTI-A1-' + Format(BatchA), 100, 2);
        WriteSettledRow(TempExcelBuf, 3, BatchA, PSP2, 'MULTI-A2-' + Format(BatchA), 150, 3);
        WriteFeeRow(TempExcelBuf, 4, BatchA, 'MULTI-AF-' + Format(BatchA), 5);
        WriteSettledRow(TempExcelBuf, 5, BatchB, PSP3, 'MULTI-B1-' + Format(BatchB), 200, 4);
        WriteFeeRow(TempExcelBuf, 6, BatchB, 'MULTI-BF-' + Format(BatchB), 4);
        TempExcelBuf.CreateNewBook(_DataSheetLbl);
        TempExcelBuf.WriteSheet(_DataSheetLbl, CompanyName(), UserId());
        TempExcelBuf.CloseBook();

        TempBlob.CreateOutStream(BlobOutStr);
        TempExcelBuf.SaveToStream(BlobOutStr, true);
        TempBlob.CreateInStream(BlobInStr);

        FileName := 'settlement_detail_batch_' + Format(BatchA) + '_' + Format(BatchB) + '.xlsx';
        AFRecWebhookRequest.Init();
        AFRecWebhookRequest.ID := 0;
        AFRecWebhookRequest."Report Name" := CopyStr(FileName, 1, MaxStrLen(AFRecWebhookRequest."Report Name"));
        AFRecWebhookRequest."Report Type" := AFRecWebhookRequest."Report Type"::"Settlement details";
        AFRecWebhookRequest."Report Download URL" := _LocalFileLbl;
        AFRecWebhookRequest.Insert();
        AFRecWebhookRequest."Report Data".CreateOutStream(ReportOutStr);
        CopyStream(ReportOutStr, BlobInStr);
        AFRecWebhookRequest.Modify();

        BaselineLogId := LastReconLogId();

        // [When] Creating settlement documents directly from the multi-batch report
        NewDocumentsList := AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        // [Then] Exactly two documents are returned (one per distinct merchant+batch pair)
        _Assert.AreEqual(2, NewDocumentsList.Count(), 'Expected exactly two reconciliation documents for batches A and B.');

        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.SetRange("Batch Number", BatchA);
        _Assert.AreEqual(1, ReconciliationHeader.Count(), 'Expected one header for batch A.');
        ReconciliationHeader.FindFirst();
        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        _Assert.AreEqual(3, ReconciliationLine.Count(), 'Batch A should contain both Settled lines and its Fee line.');

        ReconciliationHeader.SetRange("Batch Number", BatchB);
        _Assert.AreEqual(1, ReconciliationHeader.Count(), 'Expected one header for batch B.');
        ReconciliationHeader.FindFirst();
        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'Batch B should contain its Settled line and its Fee line.');

        _Assert.IsFalse(
            ReconErrorLoggedFor(BaselineLogId, 'already exist', ''),
            'Deduplicated merchant+batch pairs should not log spurious "already exist" errors.');
    end;

    [Test]
    procedure ImportProcess_DepositCorrection_SameAmountInLaterBatch_ImportsAndPosts()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        FirstBatch: Integer;
        SecondBatch: Integer;
        DepositCorrectionAmount: Decimal;
        DepositBalance: Decimal;
    begin
        Initialize();
        FirstBatch := GenerateUniqueBatchNumber();
        SecondBatch := GenerateUniqueBatchNumber();
        DepositCorrectionAmount := 25000;
        DepositBalance := GLAccountBalance(_AdyenMerchantSetup."Deposit G/L Account");

        BuildDepositCorrectionWebhookRequest(AFRecWebhookRequest, FirstBatch, DepositCorrectionAmount);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);
        BuildDepositCorrectionWebhookRequest(AFRecWebhookRequest, SecondBatch, DepositCorrectionAmount);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);

        AssertPostedDepositCorrection(FirstBatch, DepositCorrectionAmount);
        AssertPostedDepositCorrection(SecondBatch, DepositCorrectionAmount);
        _Assert.AreEqual(-2 * DepositCorrectionAmount, GLAccountBalance(_AdyenMerchantSetup."Deposit G/L Account") - DepositBalance, 'The deposit correction of each batch should be posted to the deposit account.');
    end;

    [Test]
    procedure ImportProcess_DepositCorrection_RecreateDocument_KeepsThePostedLineOnce()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        BatchNumber: Integer;
        DepositCorrectionAmount: Decimal;
        BaselineLogId: Integer;
    begin
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        DepositCorrectionAmount := 25000;
        BuildDepositCorrectionWebhookRequest(AFRecWebhookRequest, BatchNumber, DepositCorrectionAmount);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);
        AssertPostedDepositCorrection(BatchNumber, DepositCorrectionAmount);

        // The Settled row of the report has no payment to match, which leaves the document open for Recreate Document.
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.FindFirst();
        BaselineLogId := LastReconLogId();
        _Assert.AreEqual(1, AdyenTransMatching.RecreateDocumentEntries(ReconciliationHeader), 'Only the unposted Settled row should be imported again.');

        AssertPostedDepositCorrection(BatchNumber, DepositCorrectionAmount);
        _Assert.IsFalse(ReconErrorLoggedFor(BaselineLogId, 'was skipped', ''), 'A posted line that Recreate Document reads again should not be logged as a skipped row.');
    end;

    [Test]
    procedure ImportProcess_DepositCorrection_RecreateDocument_ImportsLineWithAmountPostedInEarlierBatch()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        EarlierBatch: Integer;
        LaterBatch: Integer;
        DepositCorrectionAmount: Decimal;
    begin
        Initialize();
        EarlierBatch := GenerateUniqueBatchNumber();
        LaterBatch := GenerateUniqueBatchNumber();
        DepositCorrectionAmount := 25000;
        BuildDepositCorrectionWebhookRequest(AFRecWebhookRequest, EarlierBatch, DepositCorrectionAmount);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);
        AssertPostedDepositCorrection(EarlierBatch, DepositCorrectionAmount);

        BuildDepositCorrectionWebhookRequest(AFRecWebhookRequest, LaterBatch, DepositCorrectionAmount);
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.SetRange("Batch Number", LaterBatch);
        ReconciliationHeader.FindFirst();
        _Assert.AreEqual(2, AdyenTransMatching.RecreateDocumentEntries(ReconciliationHeader), 'Both unposted rows of the later batch should be imported again.');

        FindOnlyDepositCorrection(ReconciliationLine, LaterBatch);
        ReconciliationLine.TestField("Amount(AAC)", DepositCorrectionAmount);
    end;

    [Test]
    procedure ImportProcess_FeeWithoutPSPReference_SameAmountInLaterBatch_Imports()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        TempFirstWorkbook: Record "Excel Buffer" temporary;
        TempSecondWorkbook: Record "Excel Buffer" temporary;
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        ModificationReference: Text;
        FirstBatch: Integer;
        SecondBatch: Integer;
        BaselineLogId: Integer;
    begin
        Initialize();
        ModificationReference := 'FEE-' + GenerateUniquePSPReference();
        FirstBatch := GenerateUniqueBatchNumber();
        SecondBatch := GenerateUniqueBatchNumber();
        BaselineLogId := LastReconLogId();

        WriteHeaderRow(TempFirstWorkbook);
        WriteAdjustmentRow(TempFirstWorkbook, 2, FirstBatch, _FeeTypeLbl, ModificationReference, 7, 0);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempFirstWorkbook, FirstBatch);
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        WriteHeaderRow(TempSecondWorkbook);
        WriteAdjustmentRow(TempSecondWorkbook, 2, SecondBatch, _FeeTypeLbl, ModificationReference, 7, 0);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempSecondWorkbook, SecondBatch);
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        ReconciliationLine.SetRange("Modification Reference", ModificationReference);
        ReconciliationLine.SetRange("Batch Number", FirstBatch);
        _Assert.AreEqual(1, ReconciliationLine.Count(), 'The Fee row of the first batch should be imported.');
        ReconciliationLine.SetRange("Batch Number", SecondBatch);
        _Assert.AreEqual(1, ReconciliationLine.Count(), 'A Fee row that repeats the modification reference and amount of an earlier batch should be imported.');
        _Assert.IsFalse(ReconErrorLoggedFor(BaselineLogId, 'was skipped', ''), 'Neither Fee row should be logged as a skipped row.');
    end;

    [Test]
    procedure ImportProcess_IdenticalDepositCorrectionsInOneBatch_ImportAndPostEachRow()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        BatchNumber: Integer;
        DepositBalance: Decimal;
        BaselineLogId: Integer;
    begin
        // [Scenario] Every deposit correction of a batch is imported and posted, also two with the same amount
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        DepositBalance := GLAccountBalance(_AdyenMerchantSetup."Deposit G/L Account");
        BaselineLogId := LastReconLogId();

        // [Given] A settlement report with deposit corrections of 5000, 5000 and 7000 in one batch
        BuildIdenticalDepositCorrectionsWebhookRequest(AFRecWebhookRequest, BatchNumber);

        // [When] Running the report processing entry point
        AdyenRecReportProcess.Run(AFRecWebhookRequest);

        // [Then] Each of the three rows is a posted line, and the deposit account holds the sum of their amounts
        FilterDepositCorrections(ReconciliationLine, BatchNumber);
        ReconciliationLine.SetRange(Status, ReconciliationLine.Status::Posted);
        _Assert.AreEqual(3, ReconciliationLine.Count(), 'Every deposit correction row of the batch should be imported and posted, also the two with the same amount.');
        _Assert.AreEqual(-17000, GLAccountBalance(_AdyenMerchantSetup."Deposit G/L Account") - DepositBalance, 'The deposit account should hold the amount of every deposit correction row.');

        // [Then] No row is logged as skipped
        _Assert.IsFalse(ReconErrorLoggedFor(BaselineLogId, 'was skipped', ''), 'No deposit correction row should be logged as a skipped row.');
    end;

    [Test]
    procedure ImportProcess_IdenticalDepositCorrectionsInOneBatch_RecreateDocument_KeepsEachPostedLineOnce()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        BatchNumber: Integer;
        BaselineLogId: Integer;
        ImportedRows: Integer;
    begin
        // [Scenario] Recreate Document does not import posted deposit corrections a second time, also two with the same amount
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();

        // [Given] A processed settlement report with posted deposit corrections of 5000, 5000 and 7000 in one batch.
        // Its Settled row has no payment to match, which leaves the document open for Recreate Document.
        BuildIdenticalDepositCorrectionsWebhookRequest(AFRecWebhookRequest, BatchNumber);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.FindFirst();
        BaselineLogId := LastReconLogId();

        // [When] Recreating the document
        ImportedRows := AdyenTransMatching.RecreateDocumentEntries(ReconciliationHeader);

        // [Then] Only the Settled row is imported again
        _Assert.AreEqual(1, ImportedRows, 'Only the unposted Settled row should be imported again.');

        // [Then] The three posted deposit corrections are in the document once, and none is logged as skipped
        FilterDepositCorrections(ReconciliationLine, BatchNumber);
        _Assert.AreEqual(3, ReconciliationLine.Count(), 'Recreate Document should not import a posted deposit correction a second time.');
        ReconciliationLine.SetRange(Status, ReconciliationLine.Status::Posted);
        _Assert.AreEqual(3, ReconciliationLine.Count(), 'The deposit corrections should still be posted after Recreate Document.');
        _Assert.IsFalse(ReconErrorLoggedFor(BaselineLogId, 'was skipped', ''), 'A posted line that Recreate Document reads again should not be logged as a skipped row.');
    end;

    [Test]
    procedure ImportProcess_RowsWithoutPSPReference_RecreateDocument_ImportsOnlyTheRowsThatAreNotPosted()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        TempExcelBuf: Record "Excel Buffer" temporary;
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        FirstFeeReference: Text;
        SecondFeeReference: Text;
        BatchNumber: Integer;
        ImportedRows: Integer;
    begin
        // [Scenario] Recreate Document imports the rows without a PSP reference that are not posted and leaves out the
        // posted ones, also when rows have the same amount
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        FirstFeeReference := 'FEE-' + GenerateUniquePSPReference();
        SecondFeeReference := 'FEE-' + GenerateUniquePSPReference();

        // [Given] A document imported from a report with deposit corrections of 5000, 7000 and 7000, and two Fee rows
        // that have the same amount and different modification references
        WriteHeaderRow(TempExcelBuf);
        WriteAdjustmentRow(TempExcelBuf, 2, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, 5000);
        WriteAdjustmentRow(TempExcelBuf, 3, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, 7000);
        WriteAdjustmentRow(TempExcelBuf, 4, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, 7000);
        WriteAdjustmentRow(TempExcelBuf, 5, BatchNumber, _FeeTypeLbl, FirstFeeReference, 7, 0);
        WriteAdjustmentRow(TempExcelBuf, 6, BatchNumber, _FeeTypeLbl, SecondFeeReference, 7, 0);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempExcelBuf, BatchNumber);
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        // [Given] One of the two equal deposit corrections and the second Fee row are posted; the rows above them are not
        FilterDepositCorrections(ReconciliationLine, BatchNumber);
        ReconciliationLine.SetRange("Amount(AAC)", 7000);
        MarkFirstReconLinePosted(ReconciliationLine);
        ReconciliationLine.Reset();
        ReconciliationLine.SetRange("Modification Reference", SecondFeeReference);
        MarkFirstReconLinePosted(ReconciliationLine);
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.FindFirst();

        // [When] Recreating the document
        ImportedRows := AdyenTransMatching.RecreateDocumentEntries(ReconciliationHeader);

        // [Then] The three rows that are not posted are imported again, and the two posted rows are not
        _Assert.AreEqual(3, ImportedRows, 'The three rows that are not posted should be imported again, and the two posted rows should not.');

        // [Then] Each Fee row is in the document once
        _Assert.AreEqual(1, ReconciliationLine.Count(), 'The posted Fee row should stay in the document once.');
        ReconciliationLine.SetRange("Modification Reference", FirstFeeReference);
        _Assert.AreEqual(1, ReconciliationLine.Count(), 'The Fee row that is not posted should be imported again.');

        // [Then] Each deposit correction is in the document as often as in the report
        FilterDepositCorrections(ReconciliationLine, BatchNumber);
        ReconciliationLine.SetRange("Modification Reference");
        ReconciliationLine.SetRange("Amount(AAC)", 5000);
        _Assert.AreEqual(1, ReconciliationLine.Count(), 'The deposit correction that is not posted should be imported again.');
        ReconciliationLine.SetRange("Amount(AAC)", 7000);
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'The batch should hold the posted deposit correction and the equal one imported again.');
    end;

    [Test]
    procedure ImportProcess_FeeWithoutPSPReference_SameAmountAsFeeWithPSPReference_Imports()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        TempExcelBuf: Record "Excel Buffer" temporary;
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        BatchNumber: Integer;
    begin
        // [Scenario] A Fee row without a PSP reference is imported when the batch also has a Fee row with a PSP reference
        // and the same amount
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();

        // [Given] A settlement report with a Fee row that has a PSP reference, followed by a Fee row without one and
        // with the same amount
        WriteHeaderRow(TempExcelBuf);
        WriteJournalRow(TempExcelBuf, 2, BatchNumber, GenerateUniquePSPReference(), _FeeTypeLbl, 7, 0);
        WriteAdjustmentRow(TempExcelBuf, 3, BatchNumber, _FeeTypeLbl, '', 7, 0);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempExcelBuf, BatchNumber);

        // [When] Creating the settlement document from the report
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        // [Then] Both Fee rows are lines of the document, one of them without a PSP reference
        ReconciliationLine.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationLine.SetRange("Batch Number", BatchNumber);
        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Fee);
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'Both Fee rows of the batch should be imported.');
        ReconciliationLine.SetRange("PSP Reference", '');
        _Assert.AreEqual(1, ReconciliationLine.Count(), 'A Fee row without a PSP reference should be imported next to a Fee row that has a PSP reference and the same amount.');
    end;

    [Test]
    procedure ImportProcess_RefusedChargebackRow_IsNamedInLogAndCountedOnce()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        TempFirstWorkbook: Record "Excel Buffer" temporary;
        TempSecondWorkbook: Record "Excel Buffer" temporary;
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        BatchNumber: Integer;
        BaselineLogId: Integer;
    begin
        Initialize();
        PSPReference := GenerateUniquePSPReference();

        BatchNumber := GenerateUniqueBatchNumber();
        WriteHeaderRow(TempFirstWorkbook);
        WriteJournalRow(TempFirstWorkbook, 2, BatchNumber, PSPReference, _ChargebackTypeLbl, 50, 0);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempFirstWorkbook, BatchNumber);
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        BatchNumber := GenerateUniqueBatchNumber();
        WriteHeaderRow(TempSecondWorkbook);
        WriteJournalRow(TempSecondWorkbook, 2, BatchNumber, PSPReference, _ChargebackTypeLbl, 50, 0);
        WriteJournalRow(TempSecondWorkbook, 3, BatchNumber, GenerateUniquePSPReference(), 'UnknownJournalType', 1, 0);
        WriteSettledRow(TempSecondWorkbook, 4, BatchNumber, GenerateUniquePSPReference(), 'ORD-' + Format(BatchNumber), 100, 2);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempSecondWorkbook, BatchNumber);
        BaselineLogId := LastReconLogId();
        AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Chargeback), 'A Chargeback row that repeats the PSP reference and amount of an earlier batch is still refused.');
        _Assert.IsTrue(ReconErrorLoggedFor(BaselineLogId, PSPReference, 'was skipped'), 'The refused row must be named in the reconciliation log by its PSP reference.');
        _Assert.IsTrue(ReconErrorLoggedFor(BaselineLogId, 'is incomplete', 'and 1 were skipped'), 'Only the refused row counts as skipped, not the row of the unknown journal type that follows it.');
    end;

    local procedure AssertPostedDepositCorrection(BatchNumber: Integer; ExpectedAmount: Decimal)
    var
        ReconciliationLine: Record "NPR Adyen Recon. Line";
    begin
        FindOnlyDepositCorrection(ReconciliationLine, BatchNumber);
        ReconciliationLine.TestField("Amount(AAC)", ExpectedAmount);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);
    end;

    local procedure FindOnlyDepositCorrection(var ReconciliationLine: Record "NPR Adyen Recon. Line"; BatchNumber: Integer)
    begin
        FilterDepositCorrections(ReconciliationLine, BatchNumber);
        _Assert.AreEqual(1, ReconciliationLine.Count(), StrSubstNo('Batch %1 should hold exactly one deposit correction line.', BatchNumber));
        ReconciliationLine.FindFirst();
    end;

    local procedure MarkFirstReconLinePosted(var ReconciliationLine: Record "NPR Adyen Recon. Line")
    begin
        ReconciliationLine.FindFirst();
        ReconciliationLine.Status := ReconciliationLine.Status::Posted;
        ReconciliationLine.Modify();
    end;

    local procedure FilterDepositCorrections(var ReconciliationLine: Record "NPR Adyen Recon. Line"; BatchNumber: Integer)
    begin
        ReconciliationLine.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationLine.SetRange("Batch Number", BatchNumber);
        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::DepositCorrection);
    end;

    [Test]
    procedure ImportProcess_Magento()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        BatchNumber: Integer;
        PSPReference: Code[16];
        SettledAmount: Decimal;
        FeeAmount: Decimal;
    begin
        // [Scenario] A settlement report with a Magento-style settled transaction + a Fee is imported correctly
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        PSPReference := GenerateUniquePSPReference();
        SettledAmount := 250;
        FeeAmount := 5;

        BuildWebhookRequest(AFRecWebhookRequest, BatchNumber, PSPReference, 'MAG-ORDER-' + Format(BatchNumber), SettledAmount, FeeAmount);

        AdyenRecReportProcess.Run(AFRecWebhookRequest);

        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.FindFirst();

        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'Expected exactly two recon lines (Settled + Fee) imported from the Magento scenario report');

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Settled);
        ReconciliationLine.FindFirst();
        ReconciliationLine.TestField("PSP Reference", PSPReference);
        ReconciliationLine.TestField("Amount (TCY)", SettledAmount);
        ReconciliationLine.TestField("Adyen Acc. Currency Code", _NetCurrency);

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Fee);
        _Assert.IsFalse(ReconciliationLine.IsEmpty(), 'Expected a Fee transaction-type line to be created from the Magento scenario report');
    end;

    [Test]
    procedure ImportProcess_Subscription()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        BatchNumber: Integer;
        PSPReference: Code[16];
        SettledAmount: Decimal;
        FeeAmount: Decimal;
    begin
        // [Scenario] A settlement report with a Subscription-style settled transaction + a Fee is imported correctly
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        PSPReference := GenerateUniquePSPReference();
        SettledAmount := 75;
        FeeAmount := 1;

        BuildWebhookRequest(AFRecWebhookRequest, BatchNumber, PSPReference, 'SUBS-ORDER-' + Format(BatchNumber), SettledAmount, FeeAmount);

        AdyenRecReportProcess.Run(AFRecWebhookRequest);

        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.FindFirst();

        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'Expected exactly two recon lines (Settled + Fee) imported from the Subscription scenario report');

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Settled);
        ReconciliationLine.FindFirst();
        ReconciliationLine.TestField("PSP Reference", PSPReference);
        ReconciliationLine.TestField("Amount (TCY)", SettledAmount);
        ReconciliationLine.TestField("Adyen Acc. Currency Code", _NetCurrency);

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Fee);
        _Assert.IsFalse(ReconciliationLine.IsEmpty(), 'Expected a Fee transaction-type line to be created from the Subscription scenario report');
    end;

    #endregion

    #region [Matching Process]

    [Test]
    procedure MatchingProcess_EFT()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] A recon line gets matched to an EFT Transaction Request that shares its PSP Reference and amount
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;

        // [Given] A successful EFT Transaction Request with the PSP reference and amount, not yet reconciled
        CreateEFTTransactionRequest(EFTTransactionRequest, PSPReference, Amount);

        // [Given] A recon header and an unmatched Settled line for the same PSP reference + amount
        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        // [When] Running the matching pass
        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        // [Then] The recon line is bound to the EFT transaction record and marked Matched
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"EFT Transaction");
        ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        // [Then] The header now reflects the matched status
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Matched);
        ReconciliationHeader.TestField("Failed Lines Exist", false);
    end;

    [Test]
    procedure MatchingProcess_Magento()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] A recon line gets matched to a Magento Payment Line whose Transaction ID equals the PSP Reference
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 120;

        CreateMagentoPaymentLine(MagentoPaymentLine, PSPReference, Amount);

        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"Magento Payment Line");
        ReconciliationLine.TestField("Matching Entry System ID", MagentoPaymentLine.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Matched);
    end;

    [Test]
    procedure MatchingProcess_Subscription()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        SubscrPaymentRequest: Record "NPR MM Subscr. Payment Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] A recon line gets matched to a Subscription Payment Request whose PSP Reference + amount agree
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 30;

        CreateSubscrPaymentRequest(SubscrPaymentRequest, PSPReference, Amount);

        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"Subscription Payment");
        ReconciliationLine.TestField("Matching Entry System ID", SubscrPaymentRequest.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Matched);
    end;

    [Test]
    procedure MatchingProcess_POSAPI()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] A card payment captured through the POS API gets matched, which requires POS_API to be part of the
        // Adyen integration type filter that SetEFTAdyenIntegrationFilter applies before the matcher looks up the PSP
        // reference. Without it the request is invisible to the EFT matcher and the line falls through as unmatched.
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 250;

        // [Given] An EFT Transaction Request created the way the POS API payment endpoint creates one
        CreatePOSAPIEFTTransactionRequest(EFTTransactionRequest, PSPReference, Amount);

        // [Given] A recon header and an unmatched Settled line for the same PSP reference + amount
        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        // [When] Running the matching pass
        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        // [Then] The recon line is bound to the POS API EFT transaction record and marked Matched
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"EFT Transaction");
        ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        // [Then] The header now reflects the matched status
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Matched);
        ReconciliationHeader.TestField("Failed Lines Exist", false);
    end;

    #endregion

    #region [Posting Process]

    [Test]
    procedure PostingProcess_FeeFromEFTReport()
    begin
        // [Scenario] A Fee adjustment from an EFT-style settlement report posts to the configured Fee G/L account
        AssertFeePostingPostsToFeeAccount();
    end;

    [Test]
    procedure PostingProcess_FeeFromMagentoReport()
    begin
        // [Scenario] A Fee adjustment from a Magento-style settlement report posts to the configured Fee G/L account
        AssertFeePostingPostsToFeeAccount();
    end;

    [Test]
    procedure PostingProcess_FeeFromSubscriptionReport()
    begin
        // [Scenario] A Fee adjustment from a Subscription-style settlement report posts to the configured Fee G/L account
        AssertFeePostingPostsToFeeAccount();
    end;

    [Test]
    procedure PostingProcess_FeeWithCurrencySpecificAccounts()
    var
        ReconciliationHeader: array[3] of Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: array[3] of Record "NPR Adyen Recon. Line";
        DedicatedMerchantSetup: Record "NPR Adyen Merchant Setup";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        DedicatedMerchant: Text[80];
        CurrencyCode: array[3] of Code[10];
        FeeAccount: array[3] of Code[20];
        ReconciledPaymentAccount: array[3] of Code[20];
        FeeAmount: array[3] of Decimal;
        i: Integer;
    begin
        // [Scenario] A Fee line for each of three currencies (LCY, two FCY) posts to the matching
        //            currency-specific Fee + Reconciled Payment G/L accounts from NPR Merchant Currency Setup,
        //            not the merchant-wide defaults on NPR Adyen Merchant Setup.

        // [Given] Setup, plus a dedicated merchant whose per-currency overrides are scoped to this test only.
        //         Using a separate merchant prevents the Merchant Currency Setup rows from leaking into other
        //         tests that post against the shared _MerchantAccount and assert against the default G/L accounts
        //         on NPR Adyen Merchant Setup.
        Initialize();
        DedicatedMerchant := CreateDedicatedMerchant(DedicatedMerchantSetup);

        // Pick three distinct currencies (LCY + two FCY). The FCY codes are chosen dynamically from a candidate
        // pool so the test doesn't collide with LCY in CRONUS variants where LCY happens to equal one of our
        // hardcoded picks (e.g. CRONUS Intl Ltd. uses GBP as LCY; using a hardcoded 'GBP' as CurrencyCode[3]
        // collides with CurrencyCode[1] and the second NPR Merchant Currency Setup row overwrites the first,
        // making PostEntries on header[1] post to the wrong account).
        CurrencyCode[1] := _LCYCode;
        CurrencyCode[2] := PickFCYDistinctFrom(_LCYCode, '');
        CurrencyCode[3] := PickFCYDistinctFrom(_LCYCode, CurrencyCode[2]);
        FeeAmount[1] := 4;
        FeeAmount[2] := 9;
        FeeAmount[3] := 11;

        EnsureCurrencyWithExchangeRate(CurrencyCode[2]);
        EnsureCurrencyWithExchangeRate(CurrencyCode[3]);
        for i := 1 to ArrayLen(CurrencyCode) do begin
            FeeAccount[i] := _LibraryERM.CreateGLAccountNo();
            ReconciledPaymentAccount[i] := _LibraryERM.CreateGLAccountNo();
            CreateMerchantCurrencySetup(DedicatedMerchant, CurrencyCode[i], Enum::"NPR Merchant Account"::Fee, FeeAccount[i]);
            CreateMerchantCurrencySetup(DedicatedMerchant, CurrencyCode[i], Enum::"NPR Merchant Account"::"Reconciled Payment", ReconciledPaymentAccount[i]);
        end;

        // [Given] One reconciliation header per currency with a matched Fee adjustment line in that currency,
        //         all bound to the dedicated merchant
        for i := 1 to ArrayLen(CurrencyCode) do begin
            CreateReconHeaderForMerchantAndCurrency(ReconciliationHeader[i], DedicatedMerchant, CurrencyCode[i]);
            InsertAdjustmentFeeReconLineForCurrency(ReconciliationLine[i], ReconciliationHeader[i], FeeAmount[i], CurrencyCode[i]);
            MarkHeaderMatched(ReconciliationHeader[i]);
        end;

        // [When] Posting each header
        for i := 1 to ArrayLen(CurrencyCode) do
            AdyenTransMatching.PostEntries(ReconciliationHeader[i]);

        // [Then] Each fee posted to its currency-specific Fee account and balanced to its currency-specific
        //        Reconciled Payment account — proving the NPR Merchant Currency Setup override
        for i := 1 to ArrayLen(CurrencyCode) do begin
            ReconciliationLine[i].Find();
            ReconciliationLine[i].TestField(Status, ReconciliationLine[i].Status::Posted);
            AssertFeeAndBalancingGLEntry(
              ReconciliationLine[i],
              FeeAccount[i],
              ReconciledPaymentAccount[i]);
        end;
    end;

    [Test]
    procedure PostingProcess_SubscriptionRealizedGL()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        SubscrRequest: Record "NPR MM Subscr. Request";
        SubscrPaymentRequest: Record "NPR MM Subscr. Payment Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        TransactionCurrency: Code[10];
        Amount: Decimal;
        BookedAmountLCY: Decimal;
        ExchangeRate: Decimal;
        ExpectedRealizedGL: Decimal;
        BaselineLogId: Integer;
    begin
        // [Scenario] A matched cross-currency subscription line bases Realized Gains/Losses on the payment's stored
        //            "Amount (LCY)", not a re-conversion of the settlement Amount (TCY): booked LCY 90 vs rate*TCY 120 => 30.
        Initialize();
        EnsureSubscriptionAdyenGateway();
        TransactionCurrency := 'NPSUBFX'; // synthetic currency this test controls; guarantees direct-postable realized accounts
        EnsureCurrencyWithRealizedAccounts(TransactionCurrency);

        PSPReference := GenerateUniquePSPReference();
        Amount := 100;
        ExchangeRate := 1.2;
        BookedAmountLCY := 90;
        ExpectedRealizedGL := Round(ExchangeRate * Amount) - BookedAmountLCY;

        // [Given] A captured Adyen subscription payment whose stored Amount (LCY) differs from its transaction Amount
        CreateSubscrRequestForPayment(SubscrRequest);
        CreateSubscrPaymentRequestWithLCY(SubscrPaymentRequest, SubscrRequest, PSPReference, Amount, TransactionCurrency, BookedAmountLCY);

        // [Given] A cross-currency settled recon line (Transaction Currency <> Acquirer Currency), matched to that payment
        CreateReconHeader(ReconciliationHeader);
        InsertFCYSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, TransactionCurrency, ExchangeRate);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"Subscription Payment");
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        // [When] Posting the reconciliation document
        BaselineLogId := LastReconLogId();
        AdyenTransMatching.PostEntries(ReconciliationHeader);

        // [Then] The line posts and Realized G/L = Round(rate x Amount(TCY)) - the stored booked LCY
        ReconciliationLine.Find();
        _Assert.AreEqual(ReconciliationLine.Status::Posted, ReconciliationLine.Status, StrSubstNo('Subscription line was not posted. Root-cause reconciliation-log error: %1', GetFirstReconErrorSince(BaselineLogId)));
        _Assert.AreEqual(ExpectedRealizedGL, ReconciliationLine."Realized Gains or Losses", 'Realized G/L must use the stored Amount (LCY) as basis, not a re-conversion of Amount (TCY).');

        // [Then] The matched Subscription Payment Request is reconciled
        SubscrPaymentRequest.Find();
        SubscrPaymentRequest.TestField(Reconciled, true);
    end;

    [Test]
    procedure PostingProcess_SubscriptionChargebackRealizedGL()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        SubscrRequest: Record "NPR MM Subscr. Request";
        SubscrPaymentRequest: Record "NPR MM Subscr. Payment Request";
        ReverseSubscrPaymentRequest: Record "NPR MM Subscr. Payment Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        TransactionCurrency: Code[10];
        Amount: Decimal;
        BookedAmountLCY: Decimal;
        ExchangeRate: Decimal;
        ExpectedRealizedGL: Decimal;
        BaselineLogId: Integer;
    begin
        // [Scenario] A cross-currency chargeback line (negative Amount(TCY)) matches the original positive payment, so the
        //            sign-flip must follow the line: Realized G/L = Round(rate*-100) + 90 = -30, and the created reversal
        //            inherits the negated booked LCY (-90). This is the branch every cross-currency chargeback hits.
        Initialize();
        EnsureSubscriptionAdyenGateway();
        TransactionCurrency := 'NPSUBFX';
        EnsureCurrencyWithRealizedAccounts(TransactionCurrency);

        PSPReference := GenerateUniquePSPReference();
        Amount := 100;
        ExchangeRate := 1.2;
        BookedAmountLCY := 90;
        ExpectedRealizedGL := Round(ExchangeRate * -Amount) + BookedAmountLCY;

        // [Given] A captured Adyen subscription payment (positive, already settled) with a known booked LCY.
        //         Reconciled = true both mirrors reality and stops CreateReverseSubscrPaymentRequest from mistaking the
        //         original for a pre-existing reverse (its lookup excludes reconciled rows) - the chargeback matcher only
        //         filters on Reversed, so the row still matches.
        CreateSubscrRequestForPayment(SubscrRequest);
        CreateSubscrPaymentRequestWithLCY(SubscrPaymentRequest, SubscrRequest, PSPReference, Amount, TransactionCurrency, BookedAmountLCY);
        SubscrPaymentRequest.Reconciled := true;
        SubscrPaymentRequest.Modify();

        // [Given] A cross-currency chargeback settlement line (negative) matched to that payment
        CreateReconHeader(ReconciliationHeader);
        InsertFCYChargebackReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, TransactionCurrency, ExchangeRate);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"Subscription Payment");
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        // [When] Posting the reconciliation document
        BaselineLogId := LastReconLogId();
        AdyenTransMatching.PostEntries(ReconciliationHeader);

        // [Then] Sign-flip applied: realized G/L follows the settlement line's (negative) sign
        ReconciliationLine.Find();
        _Assert.AreEqual(ReconciliationLine.Status::Posted, ReconciliationLine.Status, StrSubstNo('Chargeback line was not posted. Root-cause reconciliation-log error: %1', GetFirstReconErrorSince(BaselineLogId)));
        _Assert.AreEqual(ExpectedRealizedGL, ReconciliationLine."Realized Gains or Losses", 'Chargeback Realized G/L must follow the settlement line sign (booked LCY negated).');

        // [Then] The original is reversed and the created reversal inherited the negated booked LCY
        SubscrPaymentRequest.Find();
        SubscrPaymentRequest.TestField(Reversed, true);
        ReverseSubscrPaymentRequest.GetBySystemId(ReconciliationLine."Matching Entry System ID");
        _Assert.AreEqual(-BookedAmountLCY, ReverseSubscrPaymentRequest."Amount (LCY)", 'The reversal should inherit the negated booked Amount (LCY).');
    end;

    [Test]
    procedure PostingProcess_PostAsMissingRefundWithFees()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        LinesToPost: Record "NPR Adyen Recon. Line";
        TransactionGLEntry: Record "G/L Entry";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        AmountType: Enum "NPR Adyen Recon. Amount Type";
        RefundAmount: Decimal;
        MarkupAmount: Decimal;
        OtherCommissionsAmount: Decimal;
        PostedEntries: Integer;
    begin
        // [Scenario] 'Post as Missing' must post an unmatched line the way the matched posting
        //            (NPR Adyen EFT Trans. Posting) does, with the Missing Transaction account standing in for the
        //            POS paid-in account that a missing transaction has no document for: the signed Amount (TCY)
        //            on the Reconciled Payment account, its opposite on the Missing Transaction account, and each
        //            fee leg on its own G/L account balanced against Reconciled Payment.
        Initialize();
        RefundAmount := 1474;
        MarkupAmount := 3;
        OtherCommissionsAmount := 2;

        // [Given] An unmatched ('Failed to Match') refund line carrying markup and other commissions
        CreateReconHeader(ReconciliationHeader);
        InsertFailedToMatchRefundReconLine(ReconciliationLine, ReconciliationHeader, GenerateUniquePSPReference(), RefundAmount, MarkupAmount, OtherCommissionsAmount);
        ReconciliationLine.TestField("Amount (TCY)", -RefundAmount);

        // [When] Posting it through the 'Post as Missing' entry point
        LinesToPost.SetRange("Document No.", ReconciliationLine."Document No.");
        LinesToPost.SetRange("Line No.", ReconciliationLine."Line No.");
        PostedEntries := AdyenTransMatching.PostUnmatchedEntries(LinesToPost);

        // [Then] The line is posted and bound to the G/L Entry it created
        AssertPostedAsMissing(PostedEntries, ReconciliationLine);
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::"Posted Failed to Match");
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"G/L Entry");

        // [Then] Transaction leg: the refund credits Reconciled Payment and debits the Missing Transaction account
        AssertReconLegAndBalancingGLEntry(ReconciliationLine, AmountType::Transaction, _AdyenMerchantSetup."Reconciled Payment Acc. No.", -RefundAmount, _AdyenMerchantSetup."Missing Transaction Acc. No.");

        // [Then] Markup leg: hits the Markup G/L account, balanced against Reconciled Payment as in the matched path
        AssertReconLegAndBalancingGLEntry(ReconciliationLine, AmountType::Markup, _AdyenMerchantSetup."Markup G/L Account", MarkupAmount, _AdyenMerchantSetup."Reconciled Payment Acc. No.");

        // [Then] Other commissions leg: same account pairing
        AssertReconLegAndBalancingGLEntry(ReconciliationLine, AmountType::"Other commissions", _AdyenMerchantSetup."Other commissions G/L Account", OtherCommissionsAmount, _AdyenMerchantSetup."Reconciled Payment Acc. No.");

        // [Then] The entry the line links to - what the Matched Entry action drills into - is the transaction leg,
        //        not whichever fee leg happened to post last
        TransactionGLEntry.GetBySystemId(ReconciliationLine."Matching Entry System ID");
        TransactionGLEntry.TestField("G/L Account No.", _AdyenMerchantSetup."Reconciled Payment Acc. No.");
        TransactionGLEntry.TestField(Amount, -RefundAmount);

        // [Then] Reconciled Payment is left holding the line's net Adyen movement (the refund plus the fees Adyen
        //        charged on it), while the Missing Transaction account holds the gross the absent POS payment would
        //        have carried. Balancing the fee legs anywhere else strands their amount on Reconciled Payment and
        //        the Merchant Payout line never clears it.
        _Assert.AreEqual(-(RefundAmount + MarkupAmount + OtherCommissionsAmount), SumPostedAmount(ReconciliationLine."Posting No.", _AdyenMerchantSetup."Reconciled Payment Acc. No."), 'Reconciled Payment must end up with the net of the line, not its gross.');
        _Assert.AreEqual(RefundAmount, SumPostedAmount(ReconciliationLine."Posting No.", _AdyenMerchantSetup."Missing Transaction Acc. No."), 'The Missing Transaction account must hold the gross amount, standing in for the missing POS payment.');

        // [Then] The single line was the whole document, so the header follows it to Posted
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Posted);
    end;

    [Test]
    procedure PostingProcess_PostAsMissingDimensionsAndBalancingLeg()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        LinesToPost: Record "NPR Adyen Recon. Line";
        ReconRelation: Record "NPR Adyen Recons.Line Relation";
        DimensionValue: Record "Dimension Value";
        GenBusPostingGroup: Record "Gen. Business Posting Group";
        GenProdPostingGroup: Record "Gen. Product Posting Group";
        MarkupGLEntry: Record "G/L Entry";
        BalancingGLEntry: Record "G/L Entry";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        AmountType: Enum "NPR Adyen Recon. Amount Type";
        RefundAmount: Decimal;
        MarkupAmount: Decimal;
        PostedEntries: Integer;
    begin
        // [Scenario] Two things the matched posting does that this path has to do as well: the journal lines carry
        //            dimensions, and the balancing leg is stripped of the primary leg's VAT setup. A matched line
        //            takes its dimensions from the payment document; an unmatched line has none, so the Missing
        //            Transaction account - the account standing in for that payment - is the source, and every leg
        //            inherits from it.
        Initialize();
        RefundAmount := 500;
        MarkupAmount := 4;

        // [Given] A default dimension on the Missing Transaction account
        CreateGlobalDimension1Value(DimensionValue);
        SetDefaultDimensionOnGLAccount(_AdyenMerchantSetup."Missing Transaction Acc. No.", DimensionValue."Dimension Code", DimensionValue.Code);

        // [Given] A full posting setup on the Markup account, which the markup leg copies because it posts with
        //         'Copy VAT Setup to Jnl. Lines' - the way a real commission account is configured. The VAT rate is
        //         held at 0 so the amounts stay whole and the posting groups alone tell the story.
        SetPostingGroupsOnGLAccount(_AdyenMerchantSetup."Markup G/L Account", GenBusPostingGroup, GenProdPostingGroup);

        // [Given] An unmatched refund line carrying markup
        CreateReconHeader(ReconciliationHeader);
        InsertFailedToMatchRefundReconLine(ReconciliationLine, ReconciliationHeader, GenerateUniquePSPReference(), RefundAmount, MarkupAmount, 0);

        // [When] Posting it as missing
        LinesToPost.SetRange("Document No.", ReconciliationLine."Document No.");
        LinesToPost.SetRange("Line No.", ReconciliationLine."Line No.");
        PostedEntries := AdyenTransMatching.PostUnmatchedEntries(LinesToPost);

        AssertPostedAsMissing(PostedEntries, ReconciliationLine);
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::"Posted Failed to Match");

        // [Then] Every entry of the posting carries the Missing Transaction account's dimension - transaction leg,
        //        markup leg and both their balancing halves
        AssertDimensionOnPostedEntries(ReconciliationLine."Posting No.", DimensionValue."Dimension Code", DimensionValue.Code);

        // [Then] The markup leg copied the account's posting groups...
        ReconRelation.SetRange("Document No.", ReconciliationLine."Document No.");
        ReconRelation.SetRange("Document Line No.", ReconciliationLine."Line No.");
        ReconRelation.SetRange("Amount Type", AmountType::Markup);
        ReconRelation.FindFirst();
        MarkupGLEntry.Get(ReconRelation."GL Entry No.");
        MarkupGLEntry.TestField("Gen. Bus. Posting Group", GenBusPostingGroup.Code);
        MarkupGLEntry.TestField("Gen. Prod. Posting Group", GenProdPostingGroup.Code);

        // [Then] ...and its balancing half on Reconciled Payment did not inherit them
        BalancingGLEntry.SetRange("Transaction No.", MarkupGLEntry."Transaction No.");
        BalancingGLEntry.SetRange("G/L Account No.", _AdyenMerchantSetup."Reconciled Payment Acc. No.");
        BalancingGLEntry.FindFirst();
        BalancingGLEntry.TestField("Gen. Bus. Posting Group", '');
        BalancingGLEntry.TestField("Gen. Prod. Posting Group", '');
        BalancingGLEntry.TestField("Gen. Posting Type", BalancingGLEntry."Gen. Posting Type"::" ");
    end;

    [Test]
    procedure PostingProcess_PostAsMissingCrossCurrency()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        LinesToPost: Record "NPR Adyen Recon. Line";
        TransactionGLEntry: Record "G/L Entry";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        AmountType: Enum "NPR Adyen Recon. Amount Type";
        TransactionCurrency: Code[10];
        Amount: Decimal;
        ExchangeRate: Decimal;
        AcquirerCurrencyGross: Decimal;
        PostedEntries: Integer;
    begin
        // [Scenario] A cross-currency line posted as missing settles in the acquirer currency, as the matched
        //            posting does. Posting the transaction leg in the transaction currency instead would leave it
        //            on a different basis than the fee legs it balances against and than the Merchant Payout line
        //            that has to clear it, both of which are always in acquirer currency.
        Initialize();
        TransactionCurrency := 'NPMISSFX'; // synthetic currency this test controls, so no demo data can hold a rate for it
        EnsureCurrencyWithExchangeRate(TransactionCurrency);

        Amount := 100;
        ExchangeRate := 1.2;
        AcquirerCurrencyGross := Round(ExchangeRate * Amount);

        // [Given] An unmatched settled line whose transaction currency differs from the acquirer currency. A
        //         settlement report states the gross in both currencies, so the two figures have to differ here -
        //         otherwise the test could not tell which of them the posting used.
        CreateReconHeader(ReconciliationHeader);
        InsertFCYSettledReconLine(ReconciliationLine, ReconciliationHeader, GenerateUniquePSPReference(), Amount, TransactionCurrency, ExchangeRate);
        ReconciliationLine.Validate("Net Credit", AcquirerCurrencyGross);
        ReconciliationLine.Modify();
        MarkReconLineFailedToMatch(ReconciliationLine);
        ReconciliationLine.TestField("Amount (TCY)", Amount);
        ReconciliationLine.TestField("Amount(AAC)", AcquirerCurrencyGross);

        // [When] Posting it as missing
        LinesToPost.SetRange("Document No.", ReconciliationLine."Document No.");
        LinesToPost.SetRange("Line No.", ReconciliationLine."Line No.");
        PostedEntries := AdyenTransMatching.PostUnmatchedEntries(LinesToPost);

        AssertPostedAsMissing(PostedEntries, ReconciliationLine);
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::"Posted Failed to Match");

        // [Then] The transaction leg posts the acquirer-currency gross, not the transaction-currency one, between
        //        Reconciled Payment and the Missing Transaction account (the fixture holds the acquirer currency at
        //        1:1, so the LCY amount equals it)
        AssertReconLegAndBalancingGLEntry(ReconciliationLine, AmountType::Transaction, _AdyenMerchantSetup."Reconciled Payment Acc. No.", AcquirerCurrencyGross, _AdyenMerchantSetup."Missing Transaction Acc. No.");

        // [Then] And it posted in that currency
        TransactionGLEntry.GetBySystemId(ReconciliationLine."Matching Entry System ID");
        if _NetCurrency <> _LCYCode then
            TransactionGLEntry.TestField("Source Currency Code", _NetCurrency);
    end;

    local procedure CreateGlobalDimension1Value(var DimensionValue: Record "Dimension Value")
    var
        GLSetup: Record "General Ledger Setup";
    begin
        GLSetup.Get();
        GLSetup.TestField("Global Dimension 1 Code");
        _LibraryDimension.CreateDimensionValue(DimensionValue, GLSetup."Global Dimension 1 Code");
    end;

    local procedure SetDefaultDimensionOnGLAccount(GLAccountNo: Code[20]; DimensionCode: Code[20]; DimensionValueCode: Code[20])
    var
        DefaultDimension: Record "Default Dimension";
    begin
        if DefaultDimension.Get(Database::"G/L Account", GLAccountNo, DimensionCode) then
            DefaultDimension.Delete();
        _LibraryDimension.CreateDefaultDimension(DefaultDimension, Database::"G/L Account", GLAccountNo, DimensionCode, DimensionValueCode);
    end;

    local procedure SetPostingGroupsOnGLAccount(GLAccountNo: Code[20]; var GenBusPostingGroup: Record "Gen. Business Posting Group"; var GenProdPostingGroup: Record "Gen. Product Posting Group")
    var
        GLAccount: Record "G/L Account";
        GeneralPostingSetup: Record "General Posting Setup";
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        // The full setup is needed, not just the Gen. Bus./Prod. groups: Gen. Jnl.-Check Line rejects a line that
        // carries posting groups with a blank Gen. Posting Type, and any other type pulls in the General and VAT
        // Posting Setup for the combination. The VAT rate stays at 0 so no VAT splits the posted amounts.
        _LibraryERM.CreateGenBusPostingGroup(GenBusPostingGroup);
        _LibraryERM.CreateGenProdPostingGroup(GenProdPostingGroup);
        _LibraryERM.CreateGeneralPostingSetup(GeneralPostingSetup, GenBusPostingGroup.Code, GenProdPostingGroup.Code);
        _LibraryERM.CreateVATPostingSetupWithAccounts(VATPostingSetup, VATPostingSetup."VAT Calculation Type"::"Normal VAT", 0);

        GLAccount.Get(GLAccountNo);
        GLAccount.Validate("Gen. Posting Type", GLAccount."Gen. Posting Type"::Purchase);
        GLAccount.Validate("Gen. Bus. Posting Group", GenBusPostingGroup.Code);
        GLAccount.Validate("Gen. Prod. Posting Group", GenProdPostingGroup.Code);
        GLAccount.Validate("VAT Bus. Posting Group", VATPostingSetup."VAT Bus. Posting Group");
        GLAccount.Validate("VAT Prod. Posting Group", VATPostingSetup."VAT Prod. Posting Group");
        GLAccount.Modify(true);
    end;

    local procedure AssertPostedAsMissing(PostedEntries: Integer; ReconciliationLine: Record "NPR Adyen Recon. Line")
    begin
        if PostedEntries = 1 then
            exit;
        // PostUnmatchedEntries runs the posting codeunit inside an if, so a failure only surfaces as a count of 0.
        // Replay it here to put the swallowed error into the test result.
        _Assert.Fail(StrSubstNo('Expected the line to post as missing, %1 posted. NPR Adyen Missing Trans. Post reported: %2', PostedEntries, PostAsMissingErrorText(ReconciliationLine)));
    end;

    local procedure PostAsMissingErrorText(ReconciliationLine: Record "NPR Adyen Recon. Line"): Text
    var
        PostMissingTransaction: Codeunit "NPR Adyen Missing Trans. Post";
    begin
        ReconciliationLine.Find();
        PostMissingTransaction.PrepareRecords(ReconciliationLine);
        if PostMissingTransaction.Run() then
            exit('no error when replayed');
        exit(GetLastErrorText());
    end;

    local procedure AssertDimensionOnPostedEntries(PostingNo: Code[20]; DimensionCode: Code[20]; ExpectedDimensionValueCode: Code[20])
    var
        GLEntry: Record "G/L Entry";
        DimensionSetEntry: Record "Dimension Set Entry";
    begin
        // Asserted on the dimension set, not on Global Dimension 1 Code: GetRecDefaultDimID merges an inherited set
        // into the Dimension Set ID but only fills the shortcut codes from the leg account's own default dimensions,
        // so an inherited dimension reaches the entry through its set. The matched path behaves the same way.
        GLEntry.SetRange("Document No.", PostingNo);
        _Assert.IsFalse(GLEntry.IsEmpty(), 'Expected the posting to have created G/L entries.');
        GLEntry.FindSet();
        repeat
            if not DimensionSetEntry.Get(GLEntry."Dimension Set ID", DimensionCode) then
                _Assert.Fail(StrSubstNo('G/L Entry %1 on account %2 (Dimension Set ID %3) carries no %4 dimension - it did not inherit from the Missing Transaction account.', GLEntry."Entry No.", GLEntry."G/L Account No.", GLEntry."Dimension Set ID", DimensionCode));
            _Assert.AreEqual(ExpectedDimensionValueCode, DimensionSetEntry."Dimension Value Code", StrSubstNo('G/L Entry %1 on account %2 inherited the wrong %3 value.', GLEntry."Entry No.", GLEntry."G/L Account No.", DimensionCode));
        until GLEntry.Next() = 0;
    end;

    local procedure MarkReconLineFailedToMatch(var ReconciliationLine: Record "NPR Adyen Recon. Line")
    begin
        ReconciliationLine.Status := ReconciliationLine.Status::"Failed to Match";
        ReconciliationLine.Modify();
    end;

    local procedure SumPostedAmount(PostingNo: Code[20]; GLAccountNo: Code[20]) Total: Decimal
    var
        GLEntry: Record "G/L Entry";
    begin
        // Summed by iteration rather than CalcSums: the filter combination has no SumIndexField key on G/L Entry.
        GLEntry.SetRange("Document No.", PostingNo);
        GLEntry.SetRange("G/L Account No.", GLAccountNo);
        if GLEntry.FindSet() then
            repeat
                Total += GLEntry.Amount;
            until GLEntry.Next() = 0;
    end;

    local procedure AssertReconLegAndBalancingGLEntry(ReconciliationLine: Record "NPR Adyen Recon. Line"; AmountType: Enum "NPR Adyen Recon. Amount Type"; ExpectedAccountNo: Code[20]; ExpectedAmountLCY: Decimal; ExpectedBalancingAccountNo: Code[20])
    var
        ReconRelation: Record "NPR Adyen Recons.Line Relation";
        GLEntry: Record "G/L Entry";
        BalancingGLEntry: Record "G/L Entry";
    begin
        // [Then] A recon-line-relation row exists for this amount type, pointing at the leg's primary G/L Entry
        ReconRelation.SetRange("Document No.", ReconciliationLine."Document No.");
        ReconRelation.SetRange("Document Line No.", ReconciliationLine."Line No.");
        ReconRelation.SetRange("Amount Type", AmountType);
        ReconRelation.FindFirst();

        // [Then] That entry hit the expected account with the expected amount in LCY (the fixture rate is 1:1)
        GLEntry.Get(ReconRelation."GL Entry No.");
        GLEntry.TestField("G/L Account No.", ExpectedAccountNo);
        GLEntry.TestField(Amount, ExpectedAmountLCY);

        // [Then] The balancing half carries the opposite amount. Each leg is posted through its own
        //        Gen. Jnl.-Post Line instance, so a leg's two halves share a Transaction No. that no other leg uses.
        BalancingGLEntry.SetRange("Transaction No.", GLEntry."Transaction No.");
        BalancingGLEntry.SetRange("G/L Account No.", ExpectedBalancingAccountNo);
        BalancingGLEntry.FindFirst();
        BalancingGLEntry.TestField(Amount, -ExpectedAmountLCY);
    end;

    local procedure AssertFeePostingPostsToFeeAccount()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        FeeAmount: Decimal;
    begin
        // [Given] Setup + a matched recon header containing a single Fee line marked as an adjustment (matched to G/L Entry)
        Initialize();
        FeeAmount := 7;
        CreateReconHeader(ReconciliationHeader);
        InsertAdjustmentFeeReconLine(ReconciliationLine, ReconciliationHeader, FeeAmount);
        MarkHeaderMatched(ReconciliationHeader);

        // [When] Running the posting pass on the header
        AdyenTransMatching.PostEntries(ReconciliationHeader);

        // [Then] The Fee recon line is posted
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);

        // [Then] Both halves of the G/L pair exist: Fee account + Reconciled Payment account, with opposite amounts
        AssertFeeAndBalancingGLEntry(
          ReconciliationLine,
          _AdyenMerchantSetup."Fee G/L Account",
          _AdyenMerchantSetup."Reconciled Payment Acc. No.");

        // [Then] The header status is now Posted (single line was the only line and it was posted)
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Posted);
    end;

    local procedure AssertFeeAndBalancingGLEntry(ReconciliationLine: Record "NPR Adyen Recon. Line"; ExpectedFeeAccount: Code[20]; ExpectedReconciledPaymentAccount: Code[20])
    var
        ReconRelation: Record "NPR Adyen Recons.Line Relation";
        FeeGLEntry: Record "G/L Entry";
        BalancingGLEntry: Record "G/L Entry";
        AmountType: Enum "NPR Adyen Recon. Amount Type";
        ExpectedFeeAmountLCY: Decimal;
    begin
        // [Then] A recon-line-relation row of Amount Type 'Fee' was created with the line's Amount(AAC)
        ReconRelation.SetRange("Document No.", ReconciliationLine."Document No.");
        ReconRelation.SetRange("Document Line No.", ReconciliationLine."Line No.");
        ReconRelation.SetRange("Amount Type", AmountType::Fee);
        ReconRelation.FindFirst();
        ReconRelation.TestField(Amount, ReconciliationLine."Amount(AAC)");

        // [Then] The G/L Entry referenced by the relation hit the expected Fee G/L Account
        FeeGLEntry.Get(ReconRelation."GL Entry No.");
        FeeGLEntry.TestField("G/L Account No.", ExpectedFeeAccount);

        // [Then] Fee posting recorded -Amount(AAC) (positive fee value) against the Fee account in LCY
        ExpectedFeeAmountLCY := -ReconciliationLine."Amount(AAC)";
        FeeGLEntry.TestField(Amount, ExpectedFeeAmountLCY);

        // [Then] A balancing G/L Entry exists in the same transaction targeting the Reconciled Payment account
        BalancingGLEntry.SetRange("Transaction No.", FeeGLEntry."Transaction No.");
        BalancingGLEntry.SetRange("G/L Account No.", ExpectedReconciledPaymentAccount);
        BalancingGLEntry.FindFirst();
        BalancingGLEntry.TestField(Amount, -ExpectedFeeAmountLCY);
    end;

    #endregion

    #region [Reconcile Process]

    [Test]
    procedure ReconcileProcess_EFT()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] When automatic posting is disabled, running the Reconcile pass on a matched EFT line
        //            marks the EFT Transaction Request as Reconciled and the recon line/header as Reconciled

        // [Given] Setup with automatic posting disabled (forcing the Reconcile path instead of Post)
        Initialize();
        SetEnableAutomaticPosting(false);
        PSPReference := GenerateUniquePSPReference();
        Amount := 60;

        CreateEFTTransactionRequest(EFTTransactionRequest, PSPReference, Amount);
        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        // [Given] The line has been matched to the EFT Transaction Request
        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        // [When] Running the reconcile pass
        AdyenTransMatching.ReconcileEntries(ReconciliationHeader);

        // [Then] The matched EFT Transaction Request is now flagged as Reconciled with today's date
        EFTTransactionRequest.Find();
        EFTTransactionRequest.TestField(Reconciled, true);
        EFTTransactionRequest.TestField("Reconciliation Date", Today());

        // [Then] The recon line + header are both Reconciled
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Reconciled);
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Reconciled);
    end;

    [Test]
    procedure ReconcileProcess_Magento()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] Running the Reconcile pass on a matched Magento line marks the Magento Payment Line as Reconciled

        Initialize();
        SetEnableAutomaticPosting(false);
        PSPReference := GenerateUniquePSPReference();
        Amount := 140;

        CreateMagentoPaymentLine(MagentoPaymentLine, PSPReference, Amount);
        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        AdyenTransMatching.ReconcileEntries(ReconciliationHeader);

        MagentoPaymentLine.Find();
        MagentoPaymentLine.TestField(Reconciled, true);
        MagentoPaymentLine.TestField("Reconciliation Date", Today());

        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Reconciled);
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Reconciled);
    end;

    [Test]
    procedure ReconcileProcess_Subscription()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        SubscrPaymentRequest: Record "NPR MM Subscr. Payment Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] Running the Reconcile pass on a matched Subscription line marks the Subscr. Payment Request as Reconciled

        Initialize();
        SetEnableAutomaticPosting(false);
        PSPReference := GenerateUniquePSPReference();
        Amount := 35;

        CreateSubscrPaymentRequest(SubscrPaymentRequest, PSPReference, Amount);
        CreateReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount);

        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        AdyenTransMatching.ReconcileEntries(ReconciliationHeader);

        SubscrPaymentRequest.Find();
        SubscrPaymentRequest.TestField(Reconciled, true);
        SubscrPaymentRequest.TestField("Reconciliation Date", Today());

        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Reconciled);
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Reconciled);
    end;

    #endregion

    #region [Reverse Postings]

    [Test]
    [HandlerFunctions('MessageHandler')]
    procedure ReversePostings_RevertsLineStatusAndReversesGLEntries()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        ReconRelation: Record "NPR Adyen Recons.Line Relation";
        OriginalGLEntry: Record "G/L Entry";
        ReversingGLEntry: Record "G/L Entry";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        AmountType: Enum "NPR Adyen Recon. Amount Type";
        FeeAmount: Decimal;
    begin
        // [Scenario] Calling Reverse Postings on a posted reconciliation document creates reversal G/L entries,
        //            marks the relation rows as Reversed, and rolls the recon line/header status back to Matched

        // [Given] A fully-posted reconciliation header with a single Fee adjustment line
        Initialize();
        FeeAmount := 8;
        CreateReconHeader(ReconciliationHeader);
        InsertAdjustmentFeeReconLine(ReconciliationLine, ReconciliationHeader, FeeAmount);
        MarkHeaderMatched(ReconciliationHeader);
        AdyenTransMatching.PostEntries(ReconciliationHeader);

        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);

        // [Given] The Fee G/L Entry id from the posting (used later to confirm reversal)
        ReconRelation.SetRange("Document No.", ReconciliationLine."Document No.");
        ReconRelation.SetRange("Document Line No.", ReconciliationLine."Line No.");
        ReconRelation.SetRange("Amount Type", AmountType::Fee);
        ReconRelation.FindFirst();
        OriginalGLEntry.Get(ReconRelation."GL Entry No.");

        // [When] Reversing the document's postings
        AdyenTransMatching.ReversePostings(ReconciliationHeader);

        // [Then] The relation row is flagged Reversed
        ReconRelation.Find();
        ReconRelation.TestField(Reversed, true);

        // [Then] A reversing G/L Entry exists for the original Fee account with the opposite amount
        ReversingGLEntry.SetRange("G/L Account No.", OriginalGLEntry."G/L Account No.");
        ReversingGLEntry.SetRange(Amount, -OriginalGLEntry.Amount);
        ReversingGLEntry.SetFilter("Entry No.", '>%1', OriginalGLEntry."Entry No.");
        _Assert.IsFalse(ReversingGLEntry.IsEmpty(), 'Expected a reversing G/L Entry on the Fee account with the opposite amount of the original posting');

        // [Then] The original G/L Entry is now flagged Reversed by BC
        OriginalGLEntry.Find();
        OriginalGLEntry.TestField(Reversed, true);

        // [Then] The recon line status is rolled back from Posted to Matched, posting fields cleared
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);
        ReconciliationLine.TestField("Posting No.", '');
        ReconciliationLine.TestField("Posting Date", 0D);

        // [Then] The header status is rolled back to Matched
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, ReconciliationHeader.Status::Matched);
    end;

    #endregion

    #region [Webhook Chain]

    [Test]
    procedure WebhookChain_ReportAvailable_EmulatesFullPipeline()
    var
        AdyenWebhook: Record "NPR Adyen Webhook";
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        ProcessReportReady: Codeunit "NPR Adyen Process Report Ready";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        WebhookReference: Code[80];
        ReportFileName: Text;
        ReportURL: Text;
        BatchNumber: Integer;
        PSPReference: Code[16];
        SettledAmount: Decimal;
        FeeAmount: Decimal;
    begin
        // [Scenario] Emulate the REPORT_AVAILABLE webhook chain: a recorded NPR Adyen Webhook of that event code
        //            is processed by NPR Adyen Process Report Ready, which spawns an NPR AF Rec. Webhook Request,
        //            which the report-process codeunit then turns into a reconciliation document + lines.

        // [Given] Setup, a unique batch + PSP reference, and an XLSX prepared as the report file
        Initialize();
        BatchNumber := GenerateUniqueBatchNumber();
        PSPReference := GenerateUniquePSPReference();
        WebhookReference := CopyStr('WHREF-' + Format(BatchNumber), 1, MaxStrLen(WebhookReference));
        SettledAmount := 200;
        FeeAmount := 4;
        ReportFileName := 'settlement_detail_batch_' + Format(BatchNumber) + '.xlsx';
        ReportURL := 'https://test.invalid/' + Format(BatchNumber) + '/' + ReportFileName;

        // [Given] An NPR Adyen Webhook row of event REPORT_AVAILABLE with a JSON blob pointing at the report URL.
        //         This is what NPR Adyen Management would persist after a successful NPR AF Rec. API Request.ReceiveWebhook call;
        //         we skip the ValidateWebhookReference HTTP round-trip to Adyen since it is unreachable in tests.
        InitAdyenWebhookRecord(AdyenWebhook, WebhookReference, ReportURL, PSPReference);

        // [When] The job-queue handler for REPORT_AVAILABLE processes the webhook
        ProcessReportReady.ProcessReportReadyWebhook(AdyenWebhook);

        // [Then] The webhook is now marked Processed and a reconciliation webhook request was created from it
        AdyenWebhook.Find();
        AdyenWebhook.TestField(Status, AdyenWebhook.Status::Processed);

        AFRecWebhookRequest.SetRange("Adyen Webhook Entry No.", AdyenWebhook."Entry No.");
        AFRecWebhookRequest.FindFirst();
        AFRecWebhookRequest.TestField("Report Download URL", CopyStr(ReportURL, 1, MaxStrLen(AFRecWebhookRequest."Report Download URL")));
        AFRecWebhookRequest.TestField("Report Name", CopyStr(ReportFileName, 1, MaxStrLen(AFRecWebhookRequest."Report Name")));
        AFRecWebhookRequest.TestField("Report Type", AFRecWebhookRequest."Report Type"::"Settlement details");

        // [Given] The XLSX is injected as the request's Report Data blob (substituting for the live HTTP download
        //         that the report-process codeunit would otherwise attempt). The URL is flipped to the local-upload marker.
        InjectReportBlob(AFRecWebhookRequest, BatchNumber, PSPReference, 'CHAIN-ORDER-' + Format(BatchNumber), SettledAmount, FeeAmount);

        // [When] The report-process codeunit imports + matches + posts the now-populated request
        AdyenRecReportProcess.Run(AFRecWebhookRequest);

        // [Then] A reconciliation header was created for this batch + merchant
        ReconciliationHeader.SetRange("Batch Number", BatchNumber);
        ReconciliationHeader.SetRange("Merchant Account", _MerchantAccount);
        ReconciliationHeader.FindFirst();
        ReconciliationHeader.TestField("Document Type", ReconciliationHeader."Document Type"::"Settlement details");

        // [Then] The Settled + Fee lines from the XLSX were imported correctly
        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        _Assert.AreEqual(2, ReconciliationLine.Count(), 'Expected exactly two recon lines (Settled + Fee) created from the report referenced by the webhook');

        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Settled);
        ReconciliationLine.FindFirst();
        ReconciliationLine.TestField("PSP Reference", PSPReference);
        ReconciliationLine.TestField("Amount (TCY)", SettledAmount);
    end;

    #endregion

    #region [External Settlement feature flag]

    [Test]
    procedure ExternalSettlement_FlagOff_ReportProcessRefusedBeforeDownload()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        DedicatedMerchantSetup: Record "NPR Adyen Merchant Setup";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
        MerchantAccount: Text[80];
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] With the External Settlement flag off, the report processing (job queue) path refuses an External Settlement
        //            detail report before it downloads anything, so no document can be created from it
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        MerchantAccount := CreateDedicatedMerchant(DedicatedMerchantSetup);

        // [Given] A webhook request for an External Settlement detail report that would have to be downloaded
        BuildExternalWebhookRequest(AFRecWebhookRequest, MerchantAccount, GenerateUniquePSPReference(), 100, RemoteExternalReportURL());

        // [When] Running the report processing entry point
        asserterror AdyenRecReportProcess.Run(AFRecWebhookRequest);

        // [Then] The report type is rejected. A gate placed after the download would fail on the unreachable URL instead.
        //        asserterror rolls back the fixture as well, so only the error itself can be asserted; the rejection runs
        //        before any insert or commit, so the error guarantees nothing is persisted.
        AssertReportTypeNotSupportedError(AFRecWebhookRequest."Report Name");

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_CreateSettlementDocumentsRefusedBeforeDownload()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        DedicatedMerchantSetup: Record "NPR Adyen Merchant Setup";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        MerchantAccount: Text[80];
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] The document creation funnel itself refuses External Settlement detail reports while the flag is off,
        //            so a caller that skips the report scheme validation cannot download the report or create a document either
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        MerchantAccount := CreateDedicatedMerchant(DedicatedMerchantSetup);
        BuildExternalWebhookRequest(AFRecWebhookRequest, MerchantAccount, GenerateUniquePSPReference(), 100, RemoteExternalReportURL());

        // [When] Creating the settlement documents directly
        asserterror AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        // [Then] The report type is rejected before the download (see ExternalSettlement_FlagOff_ReportProcessRefusedBeforeDownload)
        AssertReportTypeNotSupportedError(AFRecWebhookRequest."Report Name");

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOn_CreatesExternalDocument()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        DedicatedMerchantSetup: Record "NPR Adyen Merchant Setup";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        NewDocumentsList: JsonArray;
        MerchantAccount: Text[80];
        PSPReference: Code[16];
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] With the External Settlement flag on, the hidden path still works: the report passes the scheme
        //            validation and an External Settlement detail document is created from it
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(true);
        MerchantAccount := CreateDedicatedMerchant(DedicatedMerchantSetup);
        PSPReference := GenerateUniquePSPReference();
        BuildExternalWebhookRequest(AFRecWebhookRequest, MerchantAccount, PSPReference, 100, _LocalFileLbl);

        // [When] Validating the report scheme and creating the settlement documents
        _Assert.IsTrue(AdyenTransMatching.ValidateReportScheme(AFRecWebhookRequest), 'The External Settlement detail report scheme should be valid while the feature flag is on');
        NewDocumentsList := AdyenTransMatching.CreateSettlementDocuments(AFRecWebhookRequest, false, '');

        // [Then] One External Settlement detail document with the Settled line is created
        _Assert.AreEqual(1, NewDocumentsList.Count(), 'Expected exactly one reconciliation document created from the External Settlement detail report');
        ReconciliationHeader.SetRange("Merchant Account", MerchantAccount);
        ReconciliationHeader.FindFirst();
        ReconciliationHeader.TestField("Document Type", ReconciliationHeader."Document Type"::"External Settlement detail (C)");

        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        ReconciliationLine.SetRange("Transaction Type", ReconciliationLine."Transaction Type"::Settled);
        ReconciliationLine.FindFirst();
        ReconciliationLine.TestField("PSP Reference", PSPReference);
        ReconciliationLine.TestField("Amount (TCY)", 100);

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_ImportReportByNameRefusedBeforeDownload()
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        AdyenManagement: Codeunit "NPR Adyen Management";
        ReportName: Text[100];
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] 'Import Report by Name' refuses an External Settlement detail report name before it downloads anything
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        ReportName := CopyStr('external_settlement_detail_report_' + Format(GenerateUniqueBatchNumber()) + '.xlsx', 1, MaxStrLen(ReportName));

        // [When] Emulating the webhook request for the External Settlement detail report
        asserterror AdyenManagement.EmulateWebhookRequest(ReportName, _MerchantAccount, false, AFRecWebhookRequest);

        // [Then] The report type is rejected (no HTTP call is reachable in tests, so any other outcome would be a download failure)
        AssertReportTypeNotSupportedError(ReportName);

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure WebhookChain_ExternalReport_FlagOff_CancelsWebhook()
    var
        AdyenWebhook: Record "NPR Adyen Webhook";
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ProcessReportReady: Codeunit "NPR Adyen Process Report Ready";
        WebhookReference: Code[80];
        ReportURL: Text;
        BatchNumber: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] A REPORT_AVAILABLE webhook for an External Settlement detail report is canceled while the flag is off,
        //            without creating a reconciliation report request (so nothing is downloaded or shown as failed)
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        BatchNumber := GenerateUniqueBatchNumber();
        WebhookReference := CopyStr('WHREF-EXT-' + Format(BatchNumber), 1, MaxStrLen(WebhookReference));
        ReportURL := 'https://test.invalid/' + Format(BatchNumber) + '/external_settlement_detail_report_' + Format(BatchNumber) + '.xlsx';
        InitAdyenWebhookRecord(AdyenWebhook, WebhookReference, ReportURL, GenerateUniquePSPReference());

        // [When] The job-queue handler for REPORT_AVAILABLE processes the webhook
        ProcessReportReady.ProcessReportReadyWebhook(AdyenWebhook);

        // [Then] The webhook is canceled and no reconciliation report request exists for it
        AdyenWebhook.Find();
        AdyenWebhook.TestField(Status, AdyenWebhook.Status::Canceled);
        AFRecWebhookRequest.SetRange("Adyen Webhook Entry No.", AdyenWebhook."Entry No.");
        _Assert.IsTrue(AFRecWebhookRequest.IsEmpty(), 'No reconciliation report request should be created for an External Settlement detail report while the feature flag is off');

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure WebhookChain_ExternalReport_FlagOn_CreatesRequest()
    var
        AdyenWebhook: Record "NPR Adyen Webhook";
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        ProcessReportReady: Codeunit "NPR Adyen Process Report Ready";
        WebhookReference: Code[80];
        ReportURL: Text;
        BatchNumber: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] With the flag on, a REPORT_AVAILABLE webhook for an External Settlement detail report is imported as before
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(true);
        BatchNumber := GenerateUniqueBatchNumber();
        WebhookReference := CopyStr('WHREF-EXT-' + Format(BatchNumber), 1, MaxStrLen(WebhookReference));
        ReportURL := 'https://test.invalid/' + Format(BatchNumber) + '/external_settlement_detail_report_' + Format(BatchNumber) + '.xlsx';
        InitAdyenWebhookRecord(AdyenWebhook, WebhookReference, ReportURL, GenerateUniquePSPReference());

        // [When] The job-queue handler for REPORT_AVAILABLE processes the webhook
        ProcessReportReady.ProcessReportReadyWebhook(AdyenWebhook);

        // [Then] The webhook is processed and an External Settlement detail report request was created from it
        AdyenWebhook.Find();
        AdyenWebhook.TestField(Status, AdyenWebhook.Status::Processed);
        AFRecWebhookRequest.SetRange("Adyen Webhook Entry No.", AdyenWebhook."Entry No.");
        AFRecWebhookRequest.FindFirst();
        AFRecWebhookRequest.TestField("Report Type", AFRecWebhookRequest."Report Type"::"External Settlement detail (C)");

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_DocumentActionsBlockedOnExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationPage: TestPage "NPR Adyen Reconciliation";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] An existing External Settlement detail document cannot be matched while the flag is off
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);

        // [When] Invoking 'Match Entries' on the document
        ReconciliationPage.OpenEdit();
        ReconciliationPage.GoToRecord(ReconciliationHeader);
        asserterror ReconciliationPage."Match Entries".Invoke();

        // [Then] The document type is rejected
        AssertDocumentTypeNotSupportedError(ReconciliationHeader."Document No.");
        ReconciliationPage.Close();

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_RecreateBlockedOnExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationPage: TestPage "NPR Adyen Reconciliation";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] An existing External Settlement detail document cannot be recreated (re-imported) while the flag is off
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);

        // [When] Invoking 'Recreate Document' on the document
        ReconciliationPage.OpenEdit();
        ReconciliationPage.GoToRecord(ReconciliationHeader);
        asserterror ReconciliationPage."Recreate Document".Invoke();

        // [Then] The document type is rejected
        AssertDocumentTypeNotSupportedError(ReconciliationHeader."Document No.");
        ReconciliationPage.Close();

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_PostEntriesBlockedOnExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationPage: TestPage "NPR Adyen Reconciliation";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] An existing External Settlement detail document cannot be posted while the flag is off
        //            (the check runs before the posting confirmation, so no ConfirmHandler is involved)
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);

        // [When] Invoking 'Post Entries' on the document
        ReconciliationPage.OpenEdit();
        ReconciliationPage.GoToRecord(ReconciliationHeader);
        asserterror ReconciliationPage."Post Entries".Invoke();

        // [Then] The document type is rejected
        AssertDocumentTypeNotSupportedError(ReconciliationHeader."Document No.");
        ReconciliationPage.Close();

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_SetAsReconciledBlockedOnExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationPage: TestPage "NPR Adyen Reconciliation";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] An existing External Settlement detail document cannot be set as reconciled while the flag is off
        //            (the check runs before the reconciling confirmation, so no ConfirmHandler is involved)
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);

        // [When] Invoking 'Set as Reconciled' on the document
        ReconciliationPage.OpenEdit();
        ReconciliationPage.GoToRecord(ReconciliationHeader);
        asserterror ReconciliationPage."Set as Reconciled".Invoke();

        // [Then] The document type is rejected
        AssertDocumentTypeNotSupportedError(ReconciliationHeader."Document No.");
        ReconciliationPage.Close();

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_PostAsMissingBlockedOnExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        ReconciliationPage: TestPage "NPR Adyen Reconciliation";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] Failed-to-match lines of an existing External Settlement detail document cannot be posted as missing
        //            while the flag is off, so the path cannot be used as a workaround for missing transactions
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, GenerateUniquePSPReference(), 100);
        ReconciliationLine.Status := ReconciliationLine.Status::"Failed to Match";
        ReconciliationLine.Modify();

        // [When] Invoking 'Post as Missing' on the failed-to-match line
        ReconciliationPage.OpenEdit();
        ReconciliationPage.GoToRecord(ReconciliationHeader);
        ReconciliationPage."Reconciliation Lines".First();
        asserterror ReconciliationPage."Reconciliation Lines"."Post as Missing".Invoke();

        // [Then] The document type is rejected before anything is posted
        //        (asserterror rolls back the fixture as well, so only the error itself can be asserted)
        AssertDocumentTypeNotSupportedError(ReconciliationHeader."Document No.");
        ReconciliationPage.Close();

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_TransMatchingSkipsExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        OriginalHeaderStatus: Enum "NPR Adyen Rec. Header Status";
        LogId: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] Callers other than the page actions (upgrade steps, background sessions, future callers) cannot process an
        //            existing External Settlement detail document either: the procedures skip it and log why, without raising an error
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);
        OriginalHeaderStatus := ReconciliationHeader.Status;
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, GenerateUniquePSPReference(), 100);
        LogId := LastReconLogId();

        // [When] Recreating, matching, reconciling and posting the document directly
        _Assert.AreEqual(0, AdyenTransMatching.RecreateDocumentEntries(ReconciliationHeader), 'RecreateDocumentEntries should skip an External Settlement detail document while the flag is off');
        _Assert.AreEqual(0, AdyenTransMatching.MatchEntries(ReconciliationHeader), 'MatchEntries should skip an External Settlement detail document while the flag is off');
        _Assert.IsFalse(AdyenTransMatching.ReconcileEntries(ReconciliationHeader), 'ReconcileEntries should skip an External Settlement detail document while the flag is off');
        _Assert.IsFalse(AdyenTransMatching.PostEntries(ReconciliationHeader), 'PostEntries should skip an External Settlement detail document while the flag is off');

        // [Then] The document is untouched
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::" ");
        ReconciliationHeader.Find();
        ReconciliationHeader.TestField(Status, OriginalHeaderStatus);

        // [Then] Each operation logged its own skip. ReconcileEntries and PostEntries would also return false without the guard
        //        (there is nothing matched to process), so the per-operation skip log is what proves each guard ran.
        _Assert.IsTrue(DocumentSkipLoggedFor(LogId, Enum::"NPR Adyen Rec. Log Type"::"Import Lines", ReconciliationHeader), 'Expected RecreateDocumentEntries to log that the External Settlement detail document was skipped');
        _Assert.IsTrue(DocumentSkipLoggedFor(LogId, Enum::"NPR Adyen Rec. Log Type"::"Match Transactions", ReconciliationHeader), 'Expected MatchEntries to log that the External Settlement detail document was skipped');
        _Assert.IsTrue(DocumentSkipLoggedFor(LogId, Enum::"NPR Adyen Rec. Log Type"::"Reconcile Transactions", ReconciliationHeader), 'Expected ReconcileEntries to log that the External Settlement detail document was skipped');
        _Assert.IsTrue(DocumentSkipLoggedFor(LogId, Enum::"NPR Adyen Rec. Log Type"::"Post Transactions", ReconciliationHeader), 'Expected PostEntries to log that the External Settlement detail document was skipped');

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_PostUnmatchedEntriesRefusesExternalDocument()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] Posting failed-to-match lines as missing is refused inside the procedure itself, not only by the page action
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ReconciliationHeader);
        InsertSettledReconLine(ReconciliationLine, ReconciliationHeader, GenerateUniquePSPReference(), 100);
        ReconciliationLine.Status := ReconciliationLine.Status::"Failed to Match";
        ReconciliationLine.Modify();

        // [When] Posting the document's failed-to-match lines as missing
        ReconciliationLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        asserterror AdyenTransMatching.PostUnmatchedEntries(ReconciliationLine);

        // [Then] The document type is rejected (asserterror rolls back the fixture, so only the error can be asserted)
        AssertDocumentTypeNotSupportedError(ReconciliationHeader."Document No.");

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_PostUnmatchedEntriesPostsNothingWhenSelectionIncludesExternalDocument()
    var
        SettlementHeader: Record "NPR Adyen Reconciliation Hdr";
        ExternalHeader: Record "NPR Adyen Reconciliation Hdr";
        SettlementLine: Record "NPR Adyen Recon. Line";
        ExternalLine: Record "NPR Adyen Recon. Line";
        LinesToPost: Record "NPR Adyen Recon. Line";
        GLEntry: Record "G/L Entry";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        LastGLEntryNoBefore: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] When a 'Post as Missing' selection spans a Settlement details document followed by an External Settlement
        //            detail document, the External document is rejected before anything is posted, so the Settlement document's
        //            lines are not posted either (each line is posted in its own Codeunit.Run, so a check inside the loop would come
        //            too late for the lines before it)
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);

        // [Given] A postable failed-to-match line on a Settlement details document, and one on a later External document
        CreateReconHeader(SettlementHeader);
        InsertFailedToMatchRefundReconLine(SettlementLine, SettlementHeader, GenerateUniquePSPReference(), 100, 0, 0);
        CreateExternalReconHeader(ExternalHeader);
        InsertSettledReconLine(ExternalLine, ExternalHeader, GenerateUniquePSPReference(), 100);
        ExternalLine.Status := ExternalLine.Status::"Failed to Match";
        ExternalLine.Modify();
        _Assert.IsTrue(SettlementHeader."Document No." < ExternalHeader."Document No.", 'The Settlement details document must be processed before the External one for this scenario');

        // [Given] The fixture is committed, so the rollback of the expected error cannot hide a posting that already happened
        Commit();
        if GLEntry.FindLast() then
            LastGLEntryNoBefore := GLEntry."Entry No.";

        // [When] Posting both documents' failed-to-match lines as missing
        LinesToPost.SetFilter("Document No.", '%1|%2', SettlementHeader."Document No.", ExternalHeader."Document No.");
        LinesToPost.SetRange(Status, LinesToPost.Status::"Failed to Match");
        asserterror AdyenTransMatching.PostUnmatchedEntries(LinesToPost);

        // [Then] The External document is rejected and no G/L entry was posted for the Settlement document's line
        AssertDocumentTypeNotSupportedError(ExternalHeader."Document No.");
        GLEntry.Reset();
        if GLEntry.FindLast() then;
        _Assert.AreEqual(LastGLEntryNoBefore, GLEntry."Entry No.", 'No G/L entries may be posted when the selection includes an unsupported External Settlement detail document');
        SettlementLine.Find();
        SettlementLine.TestField(Status, SettlementLine.Status::"Failed to Match");

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_ManualMatchingNotAllowedOnExternalDocument()
    var
        ExternalHeader: Record "NPR Adyen Reconciliation Hdr";
        SettlementHeader: Record "NPR Adyen Reconciliation Hdr";
        ExternalLine: Record "NPR Adyen Recon. Line";
        SettlementLine: Record "NPR Adyen Recon. Line";
        AdyenManagement: Codeunit "NPR Adyen Management";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] Failed-to-match lines can be matched manually on Settlement details documents, but not on
        //            External Settlement detail documents while the flag is off (the lookup opens read-only instead)
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateExternalReconHeader(ExternalHeader);
        InsertSettledReconLine(ExternalLine, ExternalHeader, GenerateUniquePSPReference(), 100);
        ExternalLine.Status := ExternalLine.Status::"Failed to Match";
        ExternalLine.Modify();
        CreateReconHeader(SettlementHeader);
        InsertSettledReconLine(SettlementLine, SettlementHeader, GenerateUniquePSPReference(), 100);
        SettlementLine.Status := SettlementLine.Status::"Failed to Match";
        SettlementLine.Modify();

        // [When] / [Then]
        _Assert.IsFalse(AdyenManagement.ManualMatchingAllowed(ExternalLine), 'Manual matching must not be allowed on an External Settlement detail document while the flag is off');
        _Assert.IsTrue(AdyenManagement.ManualMatchingAllowed(SettlementLine), 'Manual matching must stay allowed on a Settlement details document');

        // [When] The flag is on, [Then] manual matching is allowed on the External Settlement detail document again
        SetExternalSettlementFlag(true);
        _Assert.IsTrue(AdyenManagement.ManualMatchingAllowed(ExternalLine), 'Manual matching should be allowed on an External Settlement detail document while the flag is on');

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_FlagOff_SettlementDetailsDocumentNotBlocked()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        AdyenManagement: Codeunit "NPR Adyen Management";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] The flag only gates the External Settlement detail path: Settlement details documents and reports stay supported while it is off
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        CreateReconHeader(ReconciliationHeader);

        // [When] / [Then] The checks used by the gated actions pass for the Settlement details document and report type
        AdyenManagement.CheckDocumentTypeSupported(ReconciliationHeader);
        AdyenManagement.CheckReportTypeSupported(Enum::"NPR Adyen Report Type"::"Settlement details", 'settlement_detail_report.xlsx');
        _Assert.IsTrue(AdyenManagement.IsReportTypeSupported(Enum::"NPR Adyen Report Type"::"Settlement details"), 'Settlement details must stay supported while the External Settlement flag is off');
        _Assert.IsFalse(AdyenManagement.IsReportTypeSupported(Enum::"NPR Adyen Report Type"::"External Settlement detail (C)"), 'External Settlement detail must not be supported while the flag is off');

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure MerchantCurrencySetup_FlagOff_RejectsExternalAccountTypes()
    var
        MerchantCurrencySetup: Record "NPR Merchant Currency Setup";
        ExternalAccountTypes: List of [Enum "NPR Merchant Account"];
        ExternalAccountType: Enum "NPR Merchant Account";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] External-only Reconciliation Account Types cannot be set up while the flag is off; regular types still can
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);
        MerchantCurrencySetup.Init();
        MerchantCurrencySetup."Merchant Account Name" := _MerchantAccount;

        // [When] / [Then] A regular account type validates fine
        MerchantCurrencySetup.Validate("Reconciliation Account Type", MerchantCurrencySetup."Reconciliation Account Type"::"Merchant Payout");

        // [When] Validating each External-only account type, [Then] it is rejected
        ExternalAccountTypes.Add(ExternalAccountType::"External Merchant Payout");
        ExternalAccountTypes.Add(ExternalAccountType::"Advancement External Commission");
        ExternalAccountTypes.Add(ExternalAccountType::"Refunded External Commission");
        ExternalAccountTypes.Add(ExternalAccountType::"Settled External Commission");
        foreach ExternalAccountType in ExternalAccountTypes do begin
            // asserterror rolls back the flag row too, so pin the flag again before every attempt
            SetExternalSettlementFlag(false);
            asserterror MerchantCurrencySetup.Validate("Reconciliation Account Type", ExternalAccountType);
            _Assert.IsTrue(StrPos(GetLastErrorText(), Format(ExternalAccountType)) > 0, 'Expected account type ' + Format(ExternalAccountType) + ' to be rejected, got: ' + GetLastErrorText());
        end;

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure ExternalSettlement_MissingFlagIsTreatedAsOff()
    var
        FeatureFlag: Record "NPR Feature Flag";
        AdyenManagement: Codeunit "NPR Adyen Management";
        FlagExisted: Boolean;
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] A tenant that never got the ConfigCat flag (no row in NPR Feature Flag) keeps the External Settlement path hidden
        Initialize();
        PreviousFlagValue := AdyenManagement.ExternalSettlementReconEnabled();
        FlagExisted := FeatureFlag.Get(AdyenManagement.ExternalSettlementReconFeatureFlag());

        // [Given] The flag row does not exist
        if FlagExisted then
            FeatureFlag.Delete();

        // [Then] The path is disabled and only the External Settlement detail report type is unsupported
        _Assert.IsFalse(AdyenManagement.ExternalSettlementReconEnabled(), 'A missing feature flag must mean the External Settlement path is disabled');
        _Assert.IsFalse(AdyenManagement.IsReportTypeSupported(Enum::"NPR Adyen Report Type"::"External Settlement detail (C)"), 'External Settlement detail must not be supported without the feature flag');
        _Assert.IsTrue(AdyenManagement.IsReportTypeSupported(Enum::"NPR Adyen Report Type"::"Settlement details"), 'Settlement details must be supported without the feature flag');

        if FlagExisted then
            SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure MerchantCurrencySetup_FlagOn_AcceptsExternalAccountType()
    var
        MerchantCurrencySetup: Record "NPR Merchant Currency Setup";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] External-only Reconciliation Account Types can be set up again once the flag is on
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(true);
        MerchantCurrencySetup.Init();
        MerchantCurrencySetup."Merchant Account Name" := _MerchantAccount;

        MerchantCurrencySetup.Validate("Reconciliation Account Type", MerchantCurrencySetup."Reconciliation Account Type"::"External Merchant Payout");
        MerchantCurrencySetup.Validate("Reconciliation Account Type", MerchantCurrencySetup."Reconciliation Account Type"::"Advancement External Commission");
        MerchantCurrencySetup.Validate("Reconciliation Account Type", MerchantCurrencySetup."Reconciliation Account Type"::"Refunded External Commission");
        MerchantCurrencySetup.Validate("Reconciliation Account Type", MerchantCurrencySetup."Reconciliation Account Type"::"Settled External Commission");

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure MerchantCurrencySetupPage_RestrictedAccountTypeOffersEveryNonExternalValue()
    var
        MerchantCurrencySetup: Record "NPR Merchant Currency Setup";
        AdyenManagement: Codeunit "NPR Adyen Management";
        MerchantCurrencySetupPage: TestPage "NPR Merchant Currency Setup";
        AccountType: Enum "NPR Merchant Account";
        OfferedAccountTypes: List of [Text];
        OfferedAccountTypesText: Text;
        AccountTypeCaption: Text;
        Ordinal: Integer;
        i: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] The restricted Reconciliation Account Type control (the one every tenant sees while the flag is off) lists its
        //            values explicitly in ValuesAllowed. It must offer every account type except the External-only ones, so a value
        //            added to "NPR Merchant Account" later fails this test until the ValuesAllowed list is updated as well.
        //            The External-only check also proves the TestPage options reflect ValuesAllowed, so the test is not vacuous.
        Initialize();
        PreviousFlagValue := SetExternalSettlementFlag(false);

        // [Given] A setup row, so the repeater has a current row whose control options can be read (a fresh database has none)
        CreateMerchantCurrencySetup(_MerchantAccount, _NetCurrency, Enum::"NPR Merchant Account"::"Merchant Payout", _LibraryERM.CreateGLAccountNo());
        MerchantCurrencySetup.Get(_MerchantAccount, Enum::"NPR Merchant Account"::"Merchant Payout", _NetCurrency);

        // [Given] The values the restricted control offers (trimmed: the blank option is not reported as an empty text)
        MerchantCurrencySetupPage.OpenEdit();
        MerchantCurrencySetupPage.GoToRecord(MerchantCurrencySetup);
        for i := 1 to MerchantCurrencySetupPage."Reconciliation Account Type".OptionCount() do begin
            OfferedAccountTypes.Add(DelChr(MerchantCurrencySetupPage."Reconciliation Account Type".GetOption(i), '<>', ' '));
            OfferedAccountTypesText += '[' + MerchantCurrencySetupPage."Reconciliation Account Type".GetOption(i) + ']';
        end;
        MerchantCurrencySetupPage.Close();

        // [Then] Every account type is offered unless it is External-only. The blank value is skipped: it is not an account type
        //        (the field is NotBlank) and the control does not offer it. It is compared as a value, because Format() of an enum
        //        value with an empty caption returns its ordinal ('0'), not an empty text.
        foreach Ordinal in Enum::"NPR Merchant Account".Ordinals() do begin
            AccountType := Enum::"NPR Merchant Account".FromInteger(Ordinal);
            AccountTypeCaption := Format(AccountType);
            if AccountType <> AccountType::" " then
                if AdyenManagement.IsExternalSettlementAccountType(AccountType) then
                    _Assert.IsFalse(OfferedAccountTypes.Contains(AccountTypeCaption), StrSubstNo('External-only account type ''%1'' must not be offered while the flag is off. Offered: %2', AccountTypeCaption, OfferedAccountTypesText))
                else
                    _Assert.IsTrue(OfferedAccountTypes.Contains(AccountTypeCaption), StrSubstNo('Account type ''%1'' is missing from ValuesAllowed on page "NPR Merchant Currency Setup". Offered: %2', AccountTypeCaption, OfferedAccountTypesText));
        end;

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    [Test]
    procedure MerchantSetupPages_ExternalMerchantPayoutFieldsFollowFlag()
    var
        MerchantSetupPage: TestPage "NPR Adyen Merchant Setup";
        MerchantCurrencySetupPage: TestPage "NPR Merchant Currency Setup";
        PreviousFlagValue: Boolean;
    begin
        // [Scenario] The External Merchant Payout setup is hidden while the flag is off and shown while it is on
        Initialize();

        // [Given] The flag is off
        PreviousFlagValue := SetExternalSettlementFlag(false);

        // [Then] Merchant Setup hides the External Merchant Payout fields but keeps the Merchant Payout ones
        MerchantSetupPage.OpenEdit();
        _Assert.IsFalse(MerchantSetupPage."Acquirer Payout Acc. Type".Visible(), 'External Merchant Payout Account Type should be hidden while the flag is off');
        _Assert.IsFalse(MerchantSetupPage."Acquirer Payout Acc. No.".Visible(), 'External Merchant Payout Account No. should be hidden while the flag is off');
        _Assert.IsTrue(MerchantSetupPage."Merchant Payout Acc. No.".Visible(), 'Merchant Payout Account No. must stay visible');
        MerchantSetupPage.Close();

        // [Then] Merchant Currency Setup shows only the restricted Reconciliation Account Type control
        MerchantCurrencySetupPage.OpenEdit();
        _Assert.IsTrue(MerchantCurrencySetupPage."Reconciliation Account Type".Visible(), 'The restricted Reconciliation Account Type control should be visible while the flag is off');
        _Assert.IsFalse(MerchantCurrencySetupPage.ReconciliationAccountTypeAll.Visible(), 'The unrestricted Reconciliation Account Type control should be hidden while the flag is off');
        MerchantCurrencySetupPage.Close();

        // [Given] The flag is on
        SetExternalSettlementFlag(true);

        // [Then] Both pages show the External Merchant Payout setup
        MerchantSetupPage.OpenEdit();
        _Assert.IsTrue(MerchantSetupPage."Acquirer Payout Acc. Type".Visible(), 'External Merchant Payout Account Type should be visible while the flag is on');
        _Assert.IsTrue(MerchantSetupPage."Acquirer Payout Acc. No.".Visible(), 'External Merchant Payout Account No. should be visible while the flag is on');
        MerchantSetupPage.Close();

        MerchantCurrencySetupPage.OpenEdit();
        _Assert.IsFalse(MerchantCurrencySetupPage."Reconciliation Account Type".Visible(), 'The restricted Reconciliation Account Type control should be hidden while the flag is on');
        _Assert.IsTrue(MerchantCurrencySetupPage.ReconciliationAccountTypeAll.Visible(), 'The unrestricted Reconciliation Account Type control should be visible while the flag is on');
        MerchantCurrencySetupPage.Close();

        SetExternalSettlementFlag(PreviousFlagValue);
    end;

    #endregion

    #region [Sales Day Payout journal types]

    [Test]
    procedure SalesDayPayout_CaptureFailed_ReleasesEFTAndAllowsResettlement()
    begin
        // [Scenario] Adyen settles a card payment, books CaptureFailed in the next payout because the scheme funds never
        //            arrived, then settles the very same transaction again once they do - twice over, since the re-capture
        //            can fail as well.
        AssertSalesDayPayoutCycle(
            _SettledTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::Settled,
            _CaptureFailedTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::"CaptureFailed (Sales Day payout)",
            50, true);
    end;

    [Test]
    procedure SalesDayPayout_SettledReversed_ReleasesEFTAndAllowsResettlement()
    begin
        // [Scenario] The other settle-side reversal: Adyen claws back funds it never received within 30 days, then re-books
        //            the settlement if they arrive late. Pairs with Settled, exactly as CaptureFailed does.
        AssertSalesDayPayoutCycle(
            _SettledTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::Settled,
            _SettledReversedTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::"SettledReversed (Sales Day payout)",
            10, true);
    end;

    [Test]
    procedure SalesDayPayout_RefundNotCleared_ReleasesEFTAndAllowsReRefund()
    begin
        // [Scenario] The credit-side mirror: a refund is booked, RefundNotCleared credits it back because the funds were
        //            never cleared, and the refund is booked again.
        AssertSalesDayPayoutCycle(
            _RefundedTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::Refunded,
            _RefundNotClearedTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::"RefundNotCleared (Sales Day payout)",
            10.2, false);
    end;

    [Test]
    procedure SalesDayPayout_RefundFailed_ReleasesEFTAndAllowsReRefund()
    begin
        // [Scenario] The other refund-side reversal - the refund never reached the shopper, so Adyen credits it back.
        //            Pairs with Refunded, exactly as RefundNotCleared does.
        AssertSalesDayPayoutCycle(
            _RefundedTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::Refunded,
            _RefundFailedTypeLbl, Enum::"NPR Adyen Rec. Trans. Type"::"RefundFailed (Sales Day payout)",
            6.42, false);
    end;

    [Test]
    procedure SalesDayPayout_ReversalAboveItsRebooking_BothImportMatchAndPost()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        PSPReference: Code[16];
        PaymentAccountNo: Code[20];
        Amount: Decimal;
    begin
        // [Scenario] One payout report carries the reversal and the re-booking it releases, reversal printed first. The
        //            reversal only hands the payment entry back when it posts, and the whole document is matched before any
        //            of it posts, so the re-booking has to be able to take an entry whose release is still pending.
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;
        PaymentAccountNo := CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, Amount);

        // [Given] The original settlement, matched and posted, holding the request
        ProcessJournalReport(PSPReference, _SettledTypeLbl, 0, Amount);
        EFTTransactionRequest.Find();
        EFTTransactionRequest.TestField(Reconciled, true);

        // [When] The next payout reports SettledReversed and the re-booked Settled in that order
        ProcessTwoJournalReport(PSPReference, _SettledReversedTypeLbl, Amount, 0, _SettledTypeLbl, 0, Amount);

        // [Then] Both rows imported
        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::"SettledReversed (Sales Day payout)"), 'The reversal should have imported.');
        _Assert.AreEqual(2, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled), 'The re-booked Settled should have imported.');

        // [Then] The re-booking matched on its own rather than being left for a manual match
        FindReconLine(ReconciliationLine, PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"EFT Transaction");
        ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);

        FindReconLine(ReconciliationLine, PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::"SettledReversed (Sales Day payout)", true);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);

        // [Then] The reversal released and the re-booking claimed again, in that order, so the entry ends up claimed
        EFTTransactionRequest.Find();
        EFTTransactionRequest.TestField(Reconciled, true);
        _Assert.AreEqual(-Amount, GLAccountBalance(PaymentAccountNo), 'Reversal plus re-booking should leave the POS payment account holding one settlement.');
    end;

    [Test]
    procedure SalesDayPayout_RebookingAboveItsReversal_StillImports()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] The same report the other way round, re-booking printed above the reversal that releases it. The cycle
        //            counts only see rows already read, so judging the row where it sits would throw it away as a duplicate
        //            with no way to get it back - the document posts, and Recreate Document refuses posted documents.
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;
        CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, Amount);

        ProcessJournalReport(PSPReference, _SettledTypeLbl, 0, Amount);

        // [When] The payout prints the re-booked Settled above its SettledReversed
        ProcessTwoJournalReport(PSPReference, _SettledTypeLbl, 0, Amount, _SettledReversedTypeLbl, Amount, 0);

        // [Then] Neither row was lost - report row order does not decide what survives
        _Assert.AreEqual(2, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled), 'A re-booking printed above its reversal must still import.');
        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::"SettledReversed (Sales Day payout)"), 'The reversal should have imported.');

        FindReconLine(ReconciliationLine, PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);
    end;

    local procedure ProcessTwoJournalReport(PSPReference: Code[16]; FirstType: Text; FirstDebit: Decimal; FirstCredit: Decimal; SecondType: Text; SecondDebit: Decimal; SecondCredit: Decimal)
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
    begin
        BuildTwoJournalWebhookRequest(AFRecWebhookRequest, GenerateUniqueBatchNumber(), PSPReference, FirstType, FirstDebit, FirstCredit, SecondType, SecondDebit, SecondCredit);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);
    end;

    [Test]
    procedure SalesDayPayout_CaptureFailedCrossCurrency_PostsAgainstTheReversalSign()
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        PaymentAccountNo: Code[20];
        TransactionCurrency: Code[10];
        Amount: Decimal;
        BookedAmountLCY: Decimal;
        ExchangeRate: Decimal;
        ExpectedRealizedGL: Decimal;
        BaselineLogId: Integer;
    begin
        // [Scenario] A cross-currency CaptureFailed (negative Amount (TCY)) binds to the positive POS payment line of the
        //            Settled it undoes, so the cross-currency basis must follow the reconciliation line's sign. This is the
        //            only branch where that flip is observable; same-currency lines never reach it.
        Initialize();
        TransactionCurrency := PickFCYDistinctFrom(_NetCurrency, _LCYCode);
        EnsureCurrencyWithRealizedAccounts(TransactionCurrency);

        PSPReference := GenerateUniquePSPReference();
        Amount := 100;
        ExchangeRate := 1.2;
        BookedAmountLCY := 90;
        ExpectedRealizedGL := Round(ExchangeRate * -Amount) + BookedAmountLCY;

        // [Given] A card payment captured at the POS whose booked LCY differs from the settled amount
        PaymentAccountNo := CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, BookedAmountLCY);

        // [Given] Its Settled booking, matched and posted
        CreateReconHeader(ReconciliationHeader);
        InsertFCYReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, TransactionCurrency, ExchangeRate, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        AdyenTransMatching.PostEntries(ReconciliationHeader);
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);

        // [When] The next payout reports CaptureFailed for the same PSP reference
        Clear(AdyenTransMatching);
        CreateReconHeader(ReconciliationHeader);
        InsertFCYReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, TransactionCurrency, ExchangeRate, Enum::"NPR Adyen Rec. Trans. Type"::"CaptureFailed (Sales Day payout)", false);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);
        ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);

        BaselineLogId := LastReconLogId();
        AdyenTransMatching.PostEntries(ReconciliationHeader);

        // [Then] Realized G/L followed the reversal's sign - an unflipped basis would give -120 - 90 = -210 instead
        ReconciliationLine.Find();
        _Assert.AreEqual(ReconciliationLine.Status::Posted, ReconciliationLine.Status, StrSubstNo('CaptureFailed line was not posted. Root-cause reconciliation-log error: %1', GetFirstReconErrorSince(BaselineLogId)));
        _Assert.AreEqual(ExpectedRealizedGL, ReconciliationLine."Realized Gains or Losses", 'A cross-currency Sales Day Payout reversal must compute its realized G/L against the reconciliation line sign.');

        // [Then] The transaction pair backed the booking out of the POS payment account rather than repeating it
        _Assert.AreEqual(0, GLAccountBalance(PaymentAccountNo), 'The reversal should leave the POS payment account flat, not post the booked amount a second time.');
    end;

    [Test]
    procedure SalesDayPayout_CaptureFailedReconcileOnly_ReleasesEFT()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] With automatic posting disabled the report takes the Reconcile branch instead of the Post branch, which
        //            has its own handling for the four new types and must release the payment entry there too.
        Initialize();
        SetEnableAutomaticPosting(false);
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;

        CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, Amount);

        // [Given] The Settled booking reconciled - claiming the request
        ProcessJournalReport(PSPReference, _SettledTypeLbl, 0, Amount);
        FindReconLine(ReconciliationLine, PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Reconciled);
        EFTTransactionRequest.Find();
        EFTTransactionRequest.TestField(Reconciled, true);

        // [When] CaptureFailed for the same PSP reference is reconciled
        ProcessJournalReport(PSPReference, _CaptureFailedTypeLbl, Amount, 0);

        // [Then] The line reconciled and the request was released rather than claimed again
        FindReconLine(ReconciliationLine, PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::"CaptureFailed (Sales Day payout)", true);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Reconciled);
        ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
        EFTTransactionRequest.Find();
        EFTTransactionRequest.TestField(Reconciled, false);
        EFTTransactionRequest.TestField("Reconciliation Date", 0D);
        EFTTransactionRequest.TestField(Reversed, false);
    end;

    [Test]
    procedure SalesDayPayout_SecondBookingWithoutReversal_IsDropped()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        PSPReference: Code[16];
        Amount: Decimal;
        BaselineLogId: Integer;
    begin
        // [Scenario] The refusing side of the import guard. Two Settled bookings for one PSP reference with no reversal
        //            between them are a duplicated report row, not a re-booking, and the second must not import.
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;

        CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, Amount);
        ProcessJournalReport(PSPReference, _SettledTypeLbl, 0, Amount);
        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled), 'The first Settled should have imported.');

        // [When] The same Settled arrives again in a later payout, with nothing having undone the first
        BaselineLogId := LastReconLogId();
        ProcessJournalReport(PSPReference, _SettledTypeLbl, 0, Amount, true);

        // [Then] It was refused, and named in the log rather than being dropped silently
        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::Settled), 'A second Settled with no reversal between must be refused as a duplicate.');
        _Assert.IsTrue(ReconErrorLoggedFor(BaselineLogId, PSPReference, _SettledTypeLbl), 'The refused row must be named in the reconciliation log by journal type and PSP reference.');
        _Assert.IsTrue(ReconErrorLoggedFor(BaselineLogId, 'is incomplete', ''), 'The document must be reported as incomplete rather than successfully imported.');
    end;

    [Test]
    procedure SalesDayPayout_SecondReversalWithoutBooking_IsDropped()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        PSPReference: Code[16];
        Amount: Decimal;
        BaselineLogId: Integer;
    begin
        // [Scenario] The same guard from the reversal side: a second CaptureFailed with only one Settled behind it has
        //            nothing left to undo, so it must not import either.
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;

        CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, Amount);
        ProcessJournalReport(PSPReference, _SettledTypeLbl, 0, Amount);
        ProcessJournalReport(PSPReference, _CaptureFailedTypeLbl, Amount, 0);
        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::"CaptureFailed (Sales Day payout)"), 'The first CaptureFailed should have imported.');

        // [When] A second CaptureFailed arrives without a second Settled to undo
        BaselineLogId := LastReconLogId();
        ProcessJournalReport(PSPReference, _CaptureFailedTypeLbl, Amount, 0, true);

        // [Then] It was refused, and named in the log
        _Assert.AreEqual(1, ReconLineCount(PSPReference, Enum::"NPR Adyen Rec. Trans. Type"::"CaptureFailed (Sales Day payout)"), 'A second CaptureFailed with no outstanding booking must be refused as a duplicate.');
        _Assert.IsTrue(ReconErrorLoggedFor(BaselineLogId, PSPReference, _CaptureFailedTypeLbl), 'The refused row must be named in the reconciliation log by journal type and PSP reference.');
        _Assert.IsTrue(ReconErrorLoggedFor(BaselineLogId, 'is incomplete', ''), 'The document must be reported as incomplete rather than successfully imported.');
    end;

    [Test]
    procedure SalesDayPayout_MagentoClaim_RefusesDuplicateAndAllowsResettlement()
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        AdyenTransMatching: Codeunit "NPR Adyen Trans. Matching";
        PSPReference: Code[16];
        Amount: Decimal;
    begin
        // [Scenario] The Magento leg of the cycle, which the EFT tests never reach. Only one recon line of a given class may
        //            claim a payment line at a time, but a Sales Day Payout reversal hands that claim back - so a re-booking
        //            must be able to take it again while a plain duplicate still may not.
        Initialize();
        PSPReference := GenerateUniquePSPReference();
        Amount := 50;
        CreateMagentoPaymentLine(MagentoPaymentLine, PSPReference, Amount);

        // [Given] A Settled booking holding the claim on that payment line
        CreateReconHeader(ReconciliationHeader);
        InsertFCYReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, _NetCurrency, 1, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Table Name", ReconciliationLine."Matching Table Name"::"Magento Payment Line");
        ReconciliationLine.TestField("Matching Entry System ID", MagentoPaymentLine.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        // [When] A second Settled turns up with nothing having released that claim
        Clear(AdyenTransMatching);
        CreateReconHeader(ReconciliationHeader);
        InsertFCYReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, _NetCurrency, 1, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        // [Then] The claim guard refuses it - the payment line is already spoken for
        ReconciliationLine.Find();
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::"Failed to Match");

        // [When] A CaptureFailed releases the claim, and the settlement is then re-booked
        Clear(AdyenTransMatching);
        CreateReconHeader(ReconciliationHeader);
        InsertFCYReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, _NetCurrency, 1, Enum::"NPR Adyen Rec. Trans. Type"::"CaptureFailed (Sales Day payout)", false);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Entry System ID", MagentoPaymentLine.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);

        Clear(AdyenTransMatching);
        CreateReconHeader(ReconciliationHeader);
        InsertFCYReconLine(ReconciliationLine, ReconciliationHeader, PSPReference, Amount, _NetCurrency, 1, Enum::"NPR Adyen Rec. Trans. Type"::Settled, true);
        AdyenTransMatching.MatchEntries(ReconciliationHeader);

        // [Then] The re-booking takes the released claim, where the plain duplicate above could not
        ReconciliationLine.Find();
        ReconciliationLine.TestField("Matching Entry System ID", MagentoPaymentLine.SystemId);
        ReconciliationLine.TestField(Status, ReconciliationLine.Status::Matched);
    end;

    local procedure InsertFCYReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; PSPReference: Code[16]; Amount: Decimal; TransactionCurrency: Code[10]; ExchangeRate: Decimal; TransactionType: Enum "NPR Adyen Rec. Trans. Type"; IsCredit: Boolean)
    begin
        InitReconLineForHeader(ReconciliationLine, ReconciliationHeader);
        ReconciliationLine."PSP Reference" := PSPReference;
        ReconciliationLine."Merchant Reference" := CopyStr('REF-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Reference"));
        ReconciliationLine."Merchant Order Reference" := CopyStr('ORD-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Order Reference"));
        ReconciliationLine."Transaction Date" := CreateDateTime(Today(), Time());
        ReconciliationLine."Transaction Currency Code" := TransactionCurrency;
        ReconciliationLine."Adyen Acc. Currency Code" := _NetCurrency;
        if IsCredit then begin
            ReconciliationLine.Validate("Gross Credit", Amount);
            ReconciliationLine.Validate("Net Credit", Amount);
        end else begin
            ReconciliationLine.Validate("Gross Debit", Amount);
            ReconciliationLine.Validate("Net Debit", Amount);
        end;
        ReconciliationLine."Exchange Rate" := ExchangeRate;
        ReconciliationLine."Amount (LCY)" := ReconciliationLine."Amount(AAC)";
        ReconciliationLine."Transaction Type" := TransactionType;
        ReconciliationLine."Matching Table Name" := ReconciliationLine."Matching Table Name"::"To Be Determined";
        ReconciliationLine.Status := ReconciliationLine.Status::" ";
        ReconciliationLine.Insert();
    end;

    local procedure AssertSalesDayPayoutCycle(BookingTypeLbl: Text; BookingType: Enum "NPR Adyen Rec. Trans. Type"; ReversalTypeLbl: Text; ReversalType: Enum "NPR Adyen Rec. Trans. Type"; Amount: Decimal; BookingIsCredit: Boolean)
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        ReconciliationLine: Record "NPR Adyen Recon. Line";
        PSPReference: Code[16];
        PaymentAccountNo: Code[20];
        BookedBalance: Decimal;
        ReconciledOn: Date;
        Cycle: Integer;
    begin
        Initialize();
        PSPReference := GenerateUniquePSPReference();

        if BookingIsCredit then
            BookedBalance := -Amount
        else
            BookedBalance := Amount;

        // [Given] A card payment (or refund) captured at the POS, posted and ready to be reconciled
        PaymentAccountNo := CreatePostableEFTTransactionRequest(EFTTransactionRequest, PSPReference, -BookedBalance);

        for Cycle := 1 to 2 do begin
            // [When] The settlement report carrying the booking is processed end to end
            ReconciledOn := Today();
            ProcessJournalReportForSide(PSPReference, BookingTypeLbl, Amount, BookingIsCredit);

            // [Then] It imported despite repeating an earlier booking's PSP reference and amount, then claimed the request
            _Assert.AreEqual(Cycle, ReconLineCount(PSPReference, BookingType), StrSubstNo('Cycle %1: the booking must not be dropped as a duplicate of the one the reversal already undid.', Cycle));
            FindReconLine(ReconciliationLine, PSPReference, BookingType, true);
            ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);
            ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
            EFTTransactionRequest.Find();
            EFTTransactionRequest.TestField(Reconciled, true);
            EFTTransactionRequest.TestField("Reconciliation Date", ReconciledOn);
            _Assert.AreEqual(BookedBalance, GLAccountBalance(PaymentAccountNo), StrSubstNo('Cycle %1: the booking should move the amount across the POS payment account.', Cycle));

            // [When] A later payout reports the Sales Day Payout reversal against the same PSP reference
            ProcessJournalReportForSide(PSPReference, ReversalTypeLbl, Amount, not BookingIsCredit);

            // [Then] It bound to the same request - not a new one - and posted the amount straight back
            _Assert.AreEqual(Cycle, ReconLineCount(PSPReference, ReversalType), StrSubstNo('Cycle %1: the reversal must not be dropped as a duplicate of the earlier one.', Cycle));
            FindReconLine(ReconciliationLine, PSPReference, ReversalType, true);
            ReconciliationLine.TestField(Status, ReconciliationLine.Status::Posted);
            ReconciliationLine.TestField("Matching Entry System ID", EFTTransactionRequest.SystemId);
            _Assert.AreEqual(0, GLAccountBalance(PaymentAccountNo), StrSubstNo('Cycle %1: the reversal should back out what the booking posted, leaving the POS payment account flat.', Cycle));

            // [Then] The request is untouched again - released rather than reversed, with no reversing request created
            EFTTransactionRequest.Find();
            EFTTransactionRequest.TestField(Reconciled, false);
            EFTTransactionRequest.TestField("Reconciliation Date", 0D);
            EFTTransactionRequest.TestField(Reversed, false);
            _Assert.AreEqual(1, EFTRequestCount(PSPReference), StrSubstNo('Cycle %1: a Sales Day Payout reversal must not create a reversing EFT Transaction Request.', Cycle));
        end;
    end;

    local procedure ProcessJournalReportForSide(PSPReference: Code[16]; JournalType: Text; Amount: Decimal; IsCredit: Boolean)
    begin
        if IsCredit then
            ProcessJournalReport(PSPReference, JournalType, 0, Amount)
        else
            ProcessJournalReport(PSPReference, JournalType, Amount, 0);
    end;

    #endregion

    #region [Setup]

    local procedure Initialize()
    begin
        // Persistence contract:
        //   The BC test framework rolls back each [Test] procedure's changes implicitly. To keep the codeunit's
        //   shared fixtures alive across tests we Commit() once on first call and short-circuit thereafter via
        //   _Initialized. As a result, the records inserted below survive the whole codeunit run AND any later
        //   re-run against the same database:
        //     - NPR Adyen Setup            (singleton, primary key '')
        //     - NPR Adyen Merchant Account (key = randomized merchant name, fresh per session)
        //     - NPR Adyen Merchant Setup   (same merchant key)
        //     - No. Series + No. Series Line for reconciliation + posting document nos.
        //     - NPR Magento Payment Gateway 'ADYENTEST' (idempotent insert)
        //     - Currency + Currency Exchange Rate rows for _NetCurrency at Today() (overwritten to 1:1)
        //   We deliberately do NOT mutate the LCY code on General Ledger Setup here — tests run against
        //   whatever LCY the company already has configured. The exchange-rate row at Today() does get
        //   overwritten, but only for currencies we control via this codeunit's helpers.
        if not _Initialized then begin
            _NetCurrency := 'EUR';
            LoadLCYCode();
            EnsureCurrencyWithExchangeRate(_NetCurrency);
            InitAdyenSetup();
            _MerchantAccount := CopyStr('TestMerch-' + DelChr(Format(CreateGuid()), '=', '{}-'), 1, 80);
            InitMerchantAccount(_MerchantAccount);
            InitMerchantSetup(_MerchantAccount, _AdyenMerchantSetup);
            EnsureAdyenPaymentGateway();
            _Initialized := true;
            Commit();
        end;

        // Reset the Enable Automatic Posting flag to true on every Initialize call. The Reconcile tests flip
        // it to false but the BC test framework runs all [Test] procs in the same codeunit instance, so
        // _Initialized stays true and later tests would otherwise inherit the flipped state — making any
        // test that goes through NPR Adyen Rec. Report Process silently take the Reconcile branch instead of
        // the Post branch.
        SetEnableAutomaticPosting(true);
    end;

    local procedure InitAdyenSetup()
    var
        ReconNoSeries: Record "No. Series";
        PostingNoSeries: Record "No. Series";
        ReconNoSeriesLine: Record "No. Series Line";
        PostingNoSeriesLine: Record "No. Series Line";
    begin
        if _AdyenSetup.Get() then begin
            EnsureNoSeries(_AdyenSetup."Reconciliation Document Nos.", 'NPRAR');
            EnsureNoSeries(_AdyenSetup."Posting Document Nos.", 'NPRAP');
            if not _AdyenSetup."Enable Automatic Posting" then begin
                _AdyenSetup."Enable Automatic Posting" := true;
                _AdyenSetup.Modify();
            end;
            exit;
        end;
        _LibraryUtility.CreateNoSeries(ReconNoSeries, true, false, false);
        _LibraryUtility.CreateNoSeriesLine(ReconNoSeriesLine, ReconNoSeries.Code, 'NPRAR-0001', 'NPRAR-9999');
        _LibraryUtility.CreateNoSeries(PostingNoSeries, true, false, false);
        _LibraryUtility.CreateNoSeriesLine(PostingNoSeriesLine, PostingNoSeries.Code, 'NPRAP-0001', 'NPRAP-9999');
        _AdyenSetup.Init();
        _AdyenSetup."Primary Key" := '';
        _AdyenSetup."Enable Reconciliation" := true;
        _AdyenSetup."Enable Reconcil. Automation" := false;
        _AdyenSetup."Reconciliation Document Nos." := ReconNoSeries.Code;
        _AdyenSetup."Posting Document Nos." := PostingNoSeries.Code;
        _AdyenSetup."Enable Automatic Posting" := true;
        _AdyenSetup.Insert();
    end;

    local procedure SetEnableAutomaticPosting(Value: Boolean)
    begin
        // Toggle the setup field so tests can choose between the Post (true) and Reconcile (false) automation paths.
        // Each test instantiates its own AdyenTransMatching codeunit, so the in-codeunit GetRecordOnce cache picks
        // up this DB change on the next call.
        _AdyenSetup.Get();
        if _AdyenSetup."Enable Automatic Posting" = Value then
            exit;
        _AdyenSetup."Enable Automatic Posting" := Value;
        _AdyenSetup.Modify();
        Commit();
    end;

    local procedure EnsureNoSeries(NoSeriesCode: Code[20]; StartPrefix: Code[10])
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        if NoSeriesCode = '' then
            exit;
        if not NoSeries.Get(NoSeriesCode) then begin
            NoSeries.Init();
            NoSeries.Code := NoSeriesCode;
            NoSeries."Default Nos." := true;
            NoSeries.Insert();
        end;
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        if NoSeriesLine.IsEmpty() then
            _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeriesCode, StartPrefix + '0001', StartPrefix + '9999');
    end;

    local procedure InitMerchantAccount(MerchantAccount: Text[80])
    var
        AdyenMerchantAccount: Record "NPR Adyen Merchant Account";
    begin
        if AdyenMerchantAccount.Get(MerchantAccount) then
            exit;
        AdyenMerchantAccount.Init();
        AdyenMerchantAccount.Name := MerchantAccount;
        AdyenMerchantAccount."Company ID" := CopyStr(_CompanyAccountLbl, 1, MaxStrLen(AdyenMerchantAccount."Company ID"));
        AdyenMerchantAccount.Insert();
    end;

    local procedure InitMerchantSetup(MerchantAccount: Text[80]; var AdyenMerchantSetup: Record "NPR Adyen Merchant Setup")
    begin
        if AdyenMerchantSetup.Get(MerchantAccount) then
            exit;
        AdyenMerchantSetup.Init();
        AdyenMerchantSetup."Primary Key" := '';
        AdyenMerchantSetup."Merchant Account" := MerchantAccount;
        AdyenMerchantSetup."Deposit G/L Account" := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Fee G/L Account" := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Markup G/L Account" := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Other commissions G/L Account" := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Invoice Deduction G/L Account" := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Merchant Payout Acc. Type" := AdyenMerchantSetup."Merchant Payout Acc. Type"::"G/L Account";
        AdyenMerchantSetup."Merchant Payout Acc. No." := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Reconciled Payment Acc. Type" := AdyenMerchantSetup."Reconciled Payment Acc. Type"::"G/L Account";
        AdyenMerchantSetup."Reconciled Payment Acc. No." := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Missing Transaction Acc. Type" := AdyenMerchantSetup."Missing Transaction Acc. Type"::"G/L Account";
        AdyenMerchantSetup."Missing Transaction Acc. No." := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup."Chargeback Fees G/L Account" := _LibraryERM.CreateGLAccountNo();
        AdyenMerchantSetup.Insert();
    end;

    local procedure CreateMerchantCurrencySetup(MerchantAccount: Text[80]; CurrencyCode: Code[10]; AccountType: Enum "NPR Merchant Account"; AccountNo: Code[20])
    var
        MerchantCurrencySetup: Record "NPR Merchant Currency Setup";
    begin
        if MerchantCurrencySetup.Get(MerchantAccount, AccountType, CurrencyCode) then begin
            MerchantCurrencySetup."Account Type" := MerchantCurrencySetup."Account Type"::"G/L Account";
            MerchantCurrencySetup."Account No." := AccountNo;
            MerchantCurrencySetup.Modify();
            exit;
        end;
        MerchantCurrencySetup.Init();
        MerchantCurrencySetup."Merchant Account Name" := MerchantAccount;
        MerchantCurrencySetup."Reconciliation Account Type" := AccountType;
        MerchantCurrencySetup."NP Pay Currency Code" := CurrencyCode;
        MerchantCurrencySetup."Account Type" := MerchantCurrencySetup."Account Type"::"G/L Account";
        MerchantCurrencySetup."Account No." := AccountNo;
        MerchantCurrencySetup.Insert();
    end;

    local procedure LoadLCYCode()
    var
        GLSetup: Record "General Ledger Setup";
    begin
        // Read the company's LCY without mutating it. A previous version of this helper set LCY to 'DKK' when
        // unset, which would silently persist that mutation in the database forever. Tests now require the host
        // company to already have an LCY configured (CRONUS-style databases always do) and fail loudly otherwise.
        GLSetup.Get();
        GLSetup.TestField("LCY Code");
        _LCYCode := GLSetup."LCY Code";
    end;

    local procedure EnsureCurrency(CurrencyCode: Code[10])
    var
        Currency: Record Currency;
    begin
        if Currency.Get(CurrencyCode) then
            exit;
        Currency.Init();
        Currency.Code := CurrencyCode;
        Currency.Description := CurrencyCode;
        Currency."ISO Code" := CopyStr(CurrencyCode, 1, MaxStrLen(Currency."ISO Code"));
        Currency.Insert();
    end;

    local procedure EnsureCurrencyWithExchangeRate(CurrencyCode: Code[10])
    var
        CurrencyExchangeRate: Record "Currency Exchange Rate";
    begin
        // Force today's rate to 1:1 so the LCY value posted to the G/L Entry equals the FCY value the recon
        // line was tested with. BC picks the latest rate where Starting Date <= Posting Date, so an upsert at
        // Today() (with posting also at Today()) is what every test in this codeunit observes — regardless of
        // any older historic rates already present in the demo company.
        EnsureCurrency(CurrencyCode);
        if CurrencyCode = _LCYCode then
            exit;
        if not CurrencyExchangeRate.Get(CurrencyCode, Today()) then begin
            CurrencyExchangeRate.Init();
            CurrencyExchangeRate."Currency Code" := CurrencyCode;
            CurrencyExchangeRate."Starting Date" := Today();
            CurrencyExchangeRate.Insert();
        end;
        CurrencyExchangeRate."Exchange Rate Amount" := 1;
        CurrencyExchangeRate."Adjustment Exch. Rate Amount" := 1;
        CurrencyExchangeRate."Relational Exch. Rate Amount" := 1;
        CurrencyExchangeRate."Relational Adjmt Exch Rate Amt" := 1;
        CurrencyExchangeRate.Modify();
    end;

    local procedure EnsureAdyenPaymentGateway()
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
    begin
        // Filter by Integration Type = Adyen in ALL versions. The "Integration Type" field and the Adyen enum
        // value at ordinal 1 both exist for every supported BC version (only the Shopify value at ordinal 10 is
        // BC18+). If we skipped the filter on BC17 — or skipped setting Integration Type on the row we insert —
        // we would either (a) exit early when CRONUS already has a non-Adyen Magento Payment Gateway like PayPal,
        // or (b) create a gateway with ordinal 0 Integration Type that the production Magento matcher then filters
        // out, breaking Magento matching/reconciliation tests.
        PaymentGateway.SetRange("Integration Type", Enum::"NPR PG Integrations"::Adyen);
        if not PaymentGateway.IsEmpty() then
            exit;
        PaymentGateway.Init();
        PaymentGateway.Code := 'ADYENTEST';
        PaymentGateway."Integration Type" := Enum::"NPR PG Integrations"::Adyen;
        PaymentGateway.Description := 'Adyen Test Gateway';
        PaymentGateway.Insert();
    end;

    #endregion

    #region [Fixture helpers]

    local procedure CreateReconHeader(var ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr")
    begin
        CreateReconHeaderForMerchantAndCurrency(ReconciliationHeader, _MerchantAccount, _NetCurrency);
    end;

    local procedure CreateReconHeaderForCurrency(var ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; CurrencyCode: Code[10])
    begin
        CreateReconHeaderForMerchantAndCurrency(ReconciliationHeader, _MerchantAccount, CurrencyCode);
    end;

    local procedure CreateReconHeaderForMerchantAndCurrency(var ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; MerchantAccount: Text[80]; CurrencyCode: Code[10])
    var
#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22 or BC23)
        NoSeriesMgt: Codeunit "No. Series";
#else
        NoSeriesMgt: Codeunit NoSeriesManagement;
#endif
    begin
        ReconciliationHeader.Init();
        ReconciliationHeader."Document No." := CopyStr(NoSeriesMgt.GetNextNo(_AdyenSetup."Reconciliation Document Nos.", Today(), true), 1, 20);
        ReconciliationHeader."Document Type" := ReconciliationHeader."Document Type"::"Settlement details";
        ReconciliationHeader."Document Date" := Today();
        ReconciliationHeader."Posting Date" := Today();
        ReconciliationHeader."Batch Number" := GenerateUniqueBatchNumber();
        ReconciliationHeader."Merchant Account" := MerchantAccount;
        ReconciliationHeader."Adyen Acc. Currency Code" := CurrencyCode;
        ReconciliationHeader.Insert();
    end;

    local procedure PickFCYDistinctFrom(Excluded1: Code[10]; Excluded2: Code[10]): Code[10]
    var
        Candidates: array[6] of Code[10];
        i: Integer;
    begin
        // Returns the first three-letter ISO code from the candidate pool that is neither Excluded1 nor Excluded2.
        // Used by PostingProcess_FeeWithCurrencySpecificAccounts to pick FCY codes that don't collide with LCY
        // (or each other) regardless of which demo company the test runs against.
        Candidates[1] := 'EUR';
        Candidates[2] := 'USD';
        Candidates[3] := 'GBP';
        Candidates[4] := 'DKK';
        Candidates[5] := 'SEK';
        Candidates[6] := 'NOK';
        for i := 1 to ArrayLen(Candidates) do
            if (Candidates[i] <> Excluded1) and (Candidates[i] <> Excluded2) then
                exit(Candidates[i]);
    end;

    local procedure CreateDedicatedMerchant(var DedicatedMerchantSetup: Record "NPR Adyen Merchant Setup") MerchantAccount: Text[80]
    begin
        // Builds a fresh merchant account + default NPR Adyen Merchant Setup, used by tests that need to mutate
        // merchant-scoped configuration (e.g. NPR Merchant Currency Setup overrides) without contaminating the
        // shared _MerchantAccount.
        MerchantAccount := CopyStr('TestMerchCC-' + DelChr(Format(CreateGuid()), '=', '{}-'), 1, 80);
        InitMerchantAccount(MerchantAccount);
        InitMerchantSetup(MerchantAccount, DedicatedMerchantSetup);
    end;

    local procedure MarkHeaderMatched(var ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr")
    begin
        ReconciliationHeader.Find();
        ReconciliationHeader.Status := ReconciliationHeader.Status::Matched;
        ReconciliationHeader.Modify();
    end;

    local procedure InsertSettledReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; PSPReference: Code[16]; Amount: Decimal)
    begin
        InitReconLineForHeader(ReconciliationLine, ReconciliationHeader);
        ReconciliationLine."PSP Reference" := PSPReference;
        ReconciliationLine."Merchant Reference" := CopyStr('REF-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Reference"));
        ReconciliationLine."Merchant Order Reference" := CopyStr('ORD-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Order Reference"));
        ReconciliationLine."Transaction Date" := CreateDateTime(Today(), Time());
        ReconciliationLine."Transaction Currency Code" := _NetCurrency;
        ReconciliationLine."Adyen Acc. Currency Code" := _NetCurrency;
        ReconciliationLine.Validate("Gross Credit", Amount);
        ReconciliationLine.Validate("Net Credit", Amount);
        ReconciliationLine."Amount (LCY)" := ReconciliationLine."Amount(AAC)";
        ReconciliationLine."Transaction Type" := ReconciliationLine."Transaction Type"::Settled;
        ReconciliationLine."Matching Table Name" := ReconciliationLine."Matching Table Name"::"To Be Determined";
        ReconciliationLine.Status := ReconciliationLine.Status::" ";
        ReconciliationLine.Insert();
    end;

    local procedure InsertAdjustmentFeeReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; FeeAmount: Decimal)
    begin
        InsertAdjustmentFeeReconLineForCurrency(ReconciliationLine, ReconciliationHeader, FeeAmount, _NetCurrency);
    end;

    local procedure InsertAdjustmentFeeReconLineForCurrency(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; FeeAmount: Decimal; CurrencyCode: Code[10])
    begin
        InitReconLineForHeader(ReconciliationLine, ReconciliationHeader);
        ReconciliationLine."Merchant Reference" := CopyStr('FEE-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Reference"));
        ReconciliationLine."Merchant Order Reference" := CopyStr('FEEORD-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Order Reference"));
        ReconciliationLine."Modification Reference" := 'feeRef-' + Format(ReconciliationLine."Line No.");
        ReconciliationLine."Transaction Date" := CreateDateTime(Today(), Time());
        ReconciliationLine."Transaction Currency Code" := CurrencyCode;
        ReconciliationLine."Adyen Acc. Currency Code" := CurrencyCode;
        ReconciliationLine.Validate("Net Debit", FeeAmount);
        ReconciliationLine."Amount (LCY)" := ReconciliationLine."Amount(AAC)";
        ReconciliationLine."Transaction Type" := ReconciliationLine."Transaction Type"::Fee;
        ReconciliationLine."Matching Table Name" := ReconciliationLine."Matching Table Name"::"G/L Entry";
        ReconciliationLine.Status := ReconciliationLine.Status::"Not to be Matched";
        ReconciliationLine.Insert();
    end;

    local procedure InsertFailedToMatchRefundReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; PSPReference: Code[16]; RefundAmount: Decimal; MarkupAmount: Decimal; OtherCommissionsAmount: Decimal)
    begin
        // A refund the matcher could not bind to a payment. The Debit columns are what an Adyen settlement report
        // fills for a refund, and they drive Amount (TCY)/Amount(AAC) negative - the sign that made the
        // 'Post as Missing' orientation visible. Status 'Failed to Match' is the only status that action accepts.
        InitReconLineForHeader(ReconciliationLine, ReconciliationHeader);
        ReconciliationLine."PSP Reference" := PSPReference;
        ReconciliationLine."Merchant Reference" := CopyStr('REFUND-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Reference"));
        ReconciliationLine."Merchant Order Reference" := CopyStr('REFUNDORD-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Order Reference"));
        ReconciliationLine."Transaction Date" := CreateDateTime(Today(), Time());
        ReconciliationLine."Transaction Currency Code" := _NetCurrency;
        ReconciliationLine."Adyen Acc. Currency Code" := _NetCurrency;
        ReconciliationLine.Validate("Gross Debit", RefundAmount);
        ReconciliationLine.Validate("Net Debit", RefundAmount);
        ReconciliationLine."Amount (LCY)" := ReconciliationLine."Amount(AAC)";
        ReconciliationLine."Markup (LCY)" := MarkupAmount;
        ReconciliationLine."Other Commissions (LCY)" := OtherCommissionsAmount;
        ReconciliationLine."Transaction Type" := ReconciliationLine."Transaction Type"::Refunded;
        ReconciliationLine."Matching Table Name" := ReconciliationLine."Matching Table Name"::"To Be Determined";
        ReconciliationLine.Status := ReconciliationLine.Status::"Failed to Match";
        ReconciliationLine.Insert();
    end;

    local procedure InitReconLineForHeader(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr")
    var
        ExistingReconLine: Record "NPR Adyen Recon. Line";
    begin
        ExistingReconLine.SetRange("Document No.", ReconciliationHeader."Document No.");
        ReconciliationLine.Init();
        ReconciliationLine."Document No." := ReconciliationHeader."Document No.";
        ReconciliationLine."Line No." := 1;
        if ExistingReconLine.FindLast() then
            ReconciliationLine."Line No." := ExistingReconLine."Line No." + 1;
        ReconciliationLine."Merchant Account" := ReconciliationHeader."Merchant Account";
        ReconciliationLine."Batch Number" := ReconciliationHeader."Batch Number";
    end;

    local procedure CreateEFTTransactionRequest(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; PSPReference: Code[16]; Amount: Decimal)
    var
        AdyenCloudIntegration: Codeunit "NPR EFT Adyen Cloud Integrat.";
        SalesTicketNo: Code[20];
    begin
        // Give the request a unique Sales Ticket No. and create a matching POS Entry so the FlowField
        // "FF Moved to POS Entry" (Exist NPR POS Entry where Document No. = Sales Ticket No.) is true.
        // PostingOrReconcilingAllowed gates the EFT reconcile path on that flag; without a POS Entry it
        // marks the line as Failed to Reconcile with a "Sale not finished" log entry.
        SalesTicketNo := CopyStr('EFTT-' + DelChr(Format(CreateGuid()), '=', '{}-'), 1, 20);
        EnsurePOSEntryFor(SalesTicketNo);

        EFTTransactionRequest.Init();
        EFTTransactionRequest."Entry No." := 0;
        EFTTransactionRequest."Integration Type" := AdyenCloudIntegration.IntegrationType();
        EFTTransactionRequest."Processing Type" := EFTTransactionRequest."Processing Type"::PAYMENT;
        EFTTransactionRequest."PSP Reference" := PSPReference;
        EFTTransactionRequest."Result Amount" := Amount;
        EFTTransactionRequest."Amount Input" := Amount;
        EFTTransactionRequest."Amount Output" := Amount;
        EFTTransactionRequest.Successful := true;
        EFTTransactionRequest."Result Processed" := true;
        EFTTransactionRequest."External Result Known" := true;
        EFTTransactionRequest."Financial Impact" := true;
        EFTTransactionRequest."Currency Code" := _NetCurrency;
        EFTTransactionRequest."Sales Ticket No." := SalesTicketNo;
        EFTTransactionRequest."Sales Line ID" := CreateGuid();
        EFTTransactionRequest."Transaction Date" := Today();
        EFTTransactionRequest."Transaction Time" := Time();
        EFTTransactionRequest.Finished := CurrentDateTime();
        EFTTransactionRequest.Insert();
    end;

    local procedure CreatePOSAPIEFTTransactionRequest(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; PSPReference: Code[16]; Amount: Decimal)
    var
        ApiPOSPaymentLine: Codeunit "NPR API POS Payment Line";
        SalesTicketNo: Code[20];
    begin
        // Mirrors the field set that "NPR API POS Payment Line".CreateEFTPayment writes for a successful card payment.
        // See CreateEFTTransactionRequest for why the request needs a matching POS Entry.
        SalesTicketNo := CopyStr('POSAPI-' + DelChr(Format(CreateGuid()), '=', '{}-'), 1, 20);
        EnsurePOSEntryFor(SalesTicketNo);

        EFTTransactionRequest.Init();
        EFTTransactionRequest."Entry No." := 0;
        EFTTransactionRequest."Integration Type" := ApiPOSPaymentLine.IntegrationType();
        EFTTransactionRequest."Processing Type" := EFTTransactionRequest."Processing Type"::PAYMENT;
        EFTTransactionRequest."PSP Reference" := PSPReference;
        EFTTransactionRequest."External Transaction ID" := PSPReference;
        EFTTransactionRequest."Reference Number Output" := PSPReference;
        EFTTransactionRequest."Sales Ticket No." := SalesTicketNo;
        EFTTransactionRequest."Currency Code" := _NetCurrency;
        EFTTransactionRequest.Started := CurrentDateTime();
        EFTTransactionRequest.Finished := CurrentDateTime();
        EFTTransactionRequest."Transaction Date" := Today();
        EFTTransactionRequest."Transaction Time" := Time();
        EFTTransactionRequest.Successful := true;
        EFTTransactionRequest."Amount Input" := Amount;
        EFTTransactionRequest."Amount Output" := Amount;
        EFTTransactionRequest."Result Amount" := Amount;
        EFTTransactionRequest."Financial Impact" := true;
        EFTTransactionRequest."External Result Known" := true;
        EFTTransactionRequest."Result Processed" := true;
        EFTTransactionRequest."Sales Line ID" := CreateGuid();
        EFTTransactionRequest.Insert(true);
    end;

    local procedure CreatePostableEFTTransactionRequest(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; PSPReference: Code[16]; Amount: Decimal) PaymentAccountNo: Code[20]
    begin
        PaymentAccountNo := CreatePostableEFTTransactionRequestWithLCY(EFTTransactionRequest, PSPReference, Amount, Amount);
    end;

    local procedure CreatePostableEFTTransactionRequestWithLCY(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; PSPReference: Code[16]; Amount: Decimal; AmountLCY: Decimal) PaymentAccountNo: Code[20]
    var
        POSEntry: Record "NPR POS Entry";
        POSPaymentLine: Record "NPR POS Entry Payment Line";
        POSStoreCode: Code[10];
    begin
        CreateEFTTransactionRequest(EFTTransactionRequest, PSPReference, Amount);

        POSEntry.SetRange("Document No.", EFTTransactionRequest."Sales Ticket No.");
        POSEntry.FindFirst();

        PaymentAccountNo := CreatePOSPostingSetup(POSStoreCode);

        POSPaymentLine.Init();
        POSPaymentLine."POS Entry No." := POSEntry."Entry No.";
        POSPaymentLine."Line No." := 10000;
        POSPaymentLine."POS Store Code" := POSStoreCode;
        POSPaymentLine."Amount (LCY)" := AmountLCY;
        POSPaymentLine.Insert();

        EFTTransactionRequest."Sales Line ID" := POSPaymentLine.SystemId;
        EFTTransactionRequest.Modify();
    end;

    local procedure CreatePOSPostingSetup(var POSStoreCode: Code[10]) AccountNo: Code[20]
    var
        POSPostingSetup: Record "NPR POS Posting Setup";
    begin
        POSStoreCode := CopyStr('AR' + DelChr(Format(CreateGuid()), '=', '{}-'), 1, 10);
        AccountNo := _LibraryERM.CreateGLAccountNo();

        POSPostingSetup.Init();
        POSPostingSetup."POS Store Code" := POSStoreCode;
        POSPostingSetup."POS Payment Method Code" := '';
        POSPostingSetup."POS Payment Bin Code" := '';
        POSPostingSetup."Account Type" := POSPostingSetup."Account Type"::"G/L Account";
        POSPostingSetup."Account No." := AccountNo;
        POSPostingSetup.Insert();
    end;

    local procedure ProcessJournalReport(PSPReference: Code[16]; JournalType: Text; GrossDebit: Decimal; GrossCredit: Decimal)
    begin
        ProcessJournalReport(PSPReference, JournalType, GrossDebit, GrossCredit, false);
    end;

    local procedure ProcessJournalReport(PSPReference: Code[16]; JournalType: Text; GrossDebit: Decimal; GrossCredit: Decimal; WithFeeRow: Boolean)
    var
        AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request";
        AdyenRecReportProcess: Codeunit "NPR Adyen Rec. Report Process";
    begin
        // WithFeeRow adds a second, always-importable row. A report whose only row is refused creates no document at all,
        // which CreateSettlementDocuments reports as ImportLinesError02 and the process entry point turns into an error -
        // so the refusal path can only be observed on a report that has something else to import alongside it.
        BuildJournalWebhookRequest(AFRecWebhookRequest, GenerateUniqueBatchNumber(), PSPReference, JournalType, GrossDebit, GrossCredit, WithFeeRow);
        AdyenRecReportProcess.Run(AFRecWebhookRequest);
    end;

    local procedure FindReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; PSPReference: Code[16]; TransactionType: Enum "NPR Adyen Rec. Trans. Type"; TakeLatest: Boolean)
    begin
        FilterReconLines(ReconciliationLine, PSPReference, TransactionType);
        if TakeLatest then
            ReconciliationLine.FindLast()
        else
            ReconciliationLine.FindFirst();
    end;

    local procedure ReconLineCount(PSPReference: Code[16]; TransactionType: Enum "NPR Adyen Rec. Trans. Type"): Integer
    var
        ReconciliationLine: Record "NPR Adyen Recon. Line";
    begin
        FilterReconLines(ReconciliationLine, PSPReference, TransactionType);
        exit(ReconciliationLine.Count());
    end;

    local procedure FilterReconLines(var ReconciliationLine: Record "NPR Adyen Recon. Line"; PSPReference: Code[16]; TransactionType: Enum "NPR Adyen Rec. Trans. Type")
    begin
        ReconciliationLine.Reset();
        ReconciliationLine.SetRange("PSP Reference", PSPReference);
        ReconciliationLine.SetRange("Transaction Type", TransactionType);
    end;

    local procedure EFTRequestCount(PSPReference: Code[16]): Integer
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
    begin
        EFTTransactionRequest.SetRange("PSP Reference", PSPReference);
        exit(EFTTransactionRequest.Count());
    end;

    local procedure GLAccountBalance(AccountNo: Code[20]): Decimal
    var
        GLEntry: Record "G/L Entry";
    begin
        GLEntry.SetRange("G/L Account No.", AccountNo);
        GLEntry.CalcSums(Amount);
        exit(GLEntry.Amount);
    end;

    local procedure EnsurePOSEntryFor(SalesTicketNo: Code[20])
    var
        POSEntry: Record "NPR POS Entry";
    begin
        POSEntry.SetRange("Document No.", SalesTicketNo);
        if not POSEntry.IsEmpty() then
            exit;
        POSEntry.Init();
        POSEntry."Entry No." := 0;
        POSEntry."Document No." := SalesTicketNo;
        POSEntry."Entry Date" := Today();
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Direct Sale";
        POSEntry.Insert();
    end;

    local procedure CreateMagentoPaymentLine(var MagentoPaymentLine: Record "NPR Magento Payment Line"; PSPReference: Code[16]; Amount: Decimal)
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
        DocumentNo: Code[20];
    begin
        // Filter by Integration Type = Adyen unconditionally — the production Magento matcher filters by
        // Adyen|Shopify, so the Payment Gateway Code we stamp on the test row must point at an Adyen-typed
        // gateway. Without this filter, FindFirst() may return a pre-existing non-Adyen gateway from the
        // demo company, and the matcher's FilterPGCodes would exclude our row.
        PaymentGateway.SetRange("Integration Type", Enum::"NPR PG Integrations"::Adyen);
        PaymentGateway.FindFirst();

        DocumentNo := CopyStr('MAG-' + DelChr(Format(CreateGuid()), '=', '{}-'), 1, 20);

        MagentoPaymentLine.Init();
        MagentoPaymentLine."Document Table No." := 0;
        MagentoPaymentLine."Document Type" := MagentoPaymentLine."Document Type"::Order;
        MagentoPaymentLine."Document No." := DocumentNo;
        MagentoPaymentLine."Line No." := 10000;
        MagentoPaymentLine."Transaction ID" := PSPReference;
        MagentoPaymentLine."External Reference No." := PSPReference;
        MagentoPaymentLine.Amount := Amount;
        MagentoPaymentLine."Payment Gateway Code" := PaymentGateway.Code;
        MagentoPaymentLine."Account Type" := MagentoPaymentLine."Account Type"::"G/L Account";
        MagentoPaymentLine."Account No." := _LibraryERM.CreateGLAccountNo();
        MagentoPaymentLine."Posting Date" := Today();
        MagentoPaymentLine.Reconciled := false;
        MagentoPaymentLine.Reversed := false;
        MagentoPaymentLine.Insert();
    end;

    local procedure CreateSubscrPaymentRequest(var SubscrPaymentRequest: Record "NPR MM Subscr. Payment Request"; PSPReference: Code[16]; Amount: Decimal)
    begin
        SubscrPaymentRequest.Init();
        SubscrPaymentRequest."Entry No." := 0;
        SubscrPaymentRequest."Batch No." := 0;
        SubscrPaymentRequest.Type := SubscrPaymentRequest.Type::Payment;
        SubscrPaymentRequest.Status := SubscrPaymentRequest.Status::Captured;
        SubscrPaymentRequest.PSP := SubscrPaymentRequest.PSP::Adyen;
        SubscrPaymentRequest."PSP Reference" := PSPReference;
        SubscrPaymentRequest.Amount := Amount;
        SubscrPaymentRequest."Currency Code" := _NetCurrency;
        SubscrPaymentRequest.Reconciled := false;
        SubscrPaymentRequest.Reversed := false;
        SubscrPaymentRequest.Insert();
    end;

    local procedure LastReconLogId(): Integer
    var
        ReconciliationLog: Record "NPR Adyen Reconciliation Log";
    begin
        if ReconciliationLog.FindLast() then
            exit(ReconciliationLog.ID);
        exit(0);
    end;

    local procedure ReconErrorLoggedFor(AfterLogId: Integer; FirstFragment: Text; SecondFragment: Text): Boolean
    var
        ReconciliationLog: Record "NPR Adyen Reconciliation Log";
    begin
        ReconciliationLog.SetFilter(ID, '>%1', AfterLogId);
        ReconciliationLog.SetRange(Success, false);
        if not ReconciliationLog.FindSet() then
            exit;
        repeat
            if StrPos(ReconciliationLog.Description, FirstFragment) > 0 then
                if (SecondFragment = '') or (StrPos(ReconciliationLog.Description, SecondFragment) > 0) then
                    exit(true);
        until ReconciliationLog.Next() = 0;
    end;

    local procedure GetFirstReconErrorSince(AfterLogId: Integer): Text
    var
        ReconciliationLog: Record "NPR Adyen Reconciliation Log";
    begin
        // First failure of the run: the specific cause is logged before the generic "Couldn't post N entries" summary.
        ReconciliationLog.SetFilter(ID, '>%1', AfterLogId);
        ReconciliationLog.SetRange(Success, false);
        if ReconciliationLog.FindFirst() then
            exit(ReconciliationLog.Description);
        exit('(no failed reconciliation-log entry found)');
    end;

    local procedure EnsureSubscriptionAdyenGateway()
    var
        SubsPaymentGateway: Record "NPR MM Subs. Payment Gateway";
        SubsAdyenPGSetup: Record "NPR MM Subs Adyen PG Setup";
    begin
        if not SubsPaymentGateway.Get('ADYEN-TEST') then begin
            SubsPaymentGateway.Init();
            SubsPaymentGateway.Code := 'ADYEN-TEST';
            SubsPaymentGateway.Description := 'Test Adyen Gateway';
            SubsPaymentGateway."Integration Type" := SubsPaymentGateway."Integration Type"::Adyen;
            SubsPaymentGateway.Status := SubsPaymentGateway.Status::Enabled;
            SubsPaymentGateway.Insert();
        end;
        if not SubsAdyenPGSetup.Get('ADYEN-TEST') then begin
            SubsAdyenPGSetup.Init();
            SubsAdyenPGSetup.Code := 'ADYEN-TEST';
            SubsAdyenPGSetup."Payment Account Type" := SubsAdyenPGSetup."Payment Account Type"::"G/L Account";
            SubsAdyenPGSetup."Payment Account No." := _LibraryERM.CreateGLAccountNo();
            SubsAdyenPGSetup.Environment := SubsAdyenPGSetup.Environment::Test;
            SubsAdyenPGSetup."Merchant Name" := 'TestMerchant';
            SubsAdyenPGSetup.Insert();
        end else begin
            // Refresh to a fresh account: the sibling MMSubscrPostDimTests stamps a mandatory dimension on its account, which
            // this test (DimensionSetID = 0) cannot satisfy - reusing it would make the outcome depend on test run order.
            SubsAdyenPGSetup."Payment Account No." := _LibraryERM.CreateGLAccountNo();
            SubsAdyenPGSetup.Modify();
        end;
    end;

    local procedure EnsureCurrencyWithRealizedAccounts(CurrencyCode: Code[10])
    var
        Currency: Record Currency;
    begin
        EnsureCurrencyWithExchangeRate(CurrencyCode);
        Currency.Get(CurrencyCode);
        Currency."Realized Gains Acc." := EnsureDirectPostingAccount(Currency."Realized Gains Acc.");
        Currency."Realized Losses Acc." := EnsureDirectPostingAccount(Currency."Realized Losses Acc.");
        Currency.Modify();
    end;

    local procedure EnsureDirectPostingAccount(AccountNo: Code[20]): Code[20]
    var
        GLAccount: Record "G/L Account";
    begin
        if (AccountNo <> '') and GLAccount.Get(AccountNo) and GLAccount."Direct Posting" then
            exit(AccountNo);
        exit(_LibraryERM.CreateGLAccountNo());
    end;

    local procedure CreateSubscrRequestForPayment(var SubscrRequest: Record "NPR MM Subscr. Request")
    begin
        SubscrRequest.Init();
        SubscrRequest."Entry No." := 0;
        SubscrRequest."Posting Date" := Today();
        SubscrRequest.Insert(true);
    end;

    local procedure CreateSubscrPaymentRequestWithLCY(var SubscrPaymentRequest: Record "NPR MM Subscr. Payment Request"; SubscrRequest: Record "NPR MM Subscr. Request"; PSPReference: Code[16]; Amount: Decimal; CurrencyCode: Code[10]; AmountLCY: Decimal)
    begin
        SubscrPaymentRequest.Init();
        SubscrPaymentRequest."Entry No." := 0;
        SubscrPaymentRequest."Batch No." := 0;
        SubscrPaymentRequest."Subscr. Request Entry No." := SubscrRequest."Entry No.";
        SubscrPaymentRequest.Type := SubscrPaymentRequest.Type::Payment;
        SubscrPaymentRequest.Status := SubscrPaymentRequest.Status::Captured;
        SubscrPaymentRequest.PSP := SubscrPaymentRequest.PSP::Adyen;
        SubscrPaymentRequest."PSP Reference" := PSPReference;
        SubscrPaymentRequest.Amount := Amount;
        SubscrPaymentRequest."Currency Code" := CurrencyCode;
        SubscrPaymentRequest."Amount (LCY)" := AmountLCY; // Insert() below (not Insert(true)) so the OnInsert trigger keeps this test-set value
        SubscrPaymentRequest.Reconciled := false;
        SubscrPaymentRequest.Reversed := false;
        SubscrPaymentRequest.Insert();
    end;

    local procedure InsertFCYSettledReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; PSPReference: Code[16]; Amount: Decimal; TransactionCurrency: Code[10]; ExchangeRate: Decimal)
    begin
        InitReconLineForHeader(ReconciliationLine, ReconciliationHeader);
        ReconciliationLine."PSP Reference" := PSPReference;
        ReconciliationLine."Merchant Reference" := CopyStr('REF-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Reference"));
        ReconciliationLine."Merchant Order Reference" := CopyStr('ORD-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Order Reference"));
        ReconciliationLine."Transaction Date" := CreateDateTime(Today(), Time());
        ReconciliationLine."Transaction Currency Code" := TransactionCurrency;
        ReconciliationLine."Adyen Acc. Currency Code" := _NetCurrency;
        ReconciliationLine.Validate("Gross Credit", Amount);
        ReconciliationLine.Validate("Net Credit", Amount);
        ReconciliationLine."Exchange Rate" := ExchangeRate;
        ReconciliationLine."Amount (LCY)" := ReconciliationLine."Amount(AAC)";
        ReconciliationLine."Transaction Type" := ReconciliationLine."Transaction Type"::Settled;
        ReconciliationLine."Matching Table Name" := ReconciliationLine."Matching Table Name"::"To Be Determined";
        ReconciliationLine.Status := ReconciliationLine.Status::" ";
        ReconciliationLine.Insert();
    end;

    local procedure InsertFCYChargebackReconLine(var ReconciliationLine: Record "NPR Adyen Recon. Line"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"; PSPReference: Code[16]; Amount: Decimal; TransactionCurrency: Code[10]; ExchangeRate: Decimal)
    begin
        InitReconLineForHeader(ReconciliationLine, ReconciliationHeader);
        ReconciliationLine."PSP Reference" := PSPReference;
        ReconciliationLine."Merchant Reference" := CopyStr('CB-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Reference"));
        ReconciliationLine."Merchant Order Reference" := CopyStr('CBORD-' + Format(ReconciliationLine."Line No."), 1, MaxStrLen(ReconciliationLine."Merchant Order Reference"));
        ReconciliationLine."Transaction Date" := CreateDateTime(Today(), Time());
        ReconciliationLine."Transaction Currency Code" := TransactionCurrency;
        ReconciliationLine."Adyen Acc. Currency Code" := _NetCurrency;
        ReconciliationLine.Validate("Gross Debit", Amount); // debit => negative Amount(TCY), i.e. money charged back
        ReconciliationLine.Validate("Net Debit", Amount);
        ReconciliationLine."Exchange Rate" := ExchangeRate;
        ReconciliationLine."Amount (LCY)" := ReconciliationLine."Amount(AAC)";
        ReconciliationLine."Transaction Type" := ReconciliationLine."Transaction Type"::Chargeback;
        ReconciliationLine."Matching Table Name" := ReconciliationLine."Matching Table Name"::"To Be Determined";
        ReconciliationLine.Status := ReconciliationLine.Status::" ";
        ReconciliationLine.Insert();
    end;

    local procedure GenerateUniquePSPReference(): Code[16]
    var
        Guid: Guid;
        GuidText: Text;
        Reference: Text;
    begin
        Guid := CreateGuid();
        GuidText := DelChr(Format(Guid), '=', '{}-');
        Reference := 'P' + CopyStr(GuidText, 1, 15);
        exit(UpperCase(CopyStr(Reference, 1, 16)));
    end;

    local procedure GenerateUniqueBatchNumber(): Integer
    var
        ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr";
    begin
        if _BatchNumberSeed = 0 then begin
            ReconciliationHeader.SetCurrentKey("Batch Number");
            if ReconciliationHeader.FindLast() then
                _BatchNumberSeed := ReconciliationHeader."Batch Number" + 1
            else
                _BatchNumberSeed := 1000000;
        end else
            _BatchNumberSeed += 1;
        exit(_BatchNumberSeed);
    end;

    #endregion

    #region [XLSX builders]

    local procedure BuildWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer; PSPReference: Code[16]; MerchantOrderRef: Text; SettledAmount: Decimal; FeeAmount: Decimal)
    var
        TempBlob: Codeunit "Temp Blob";
        BlobInStr: InStream;
        ReportOutStr: OutStream;
        FileName: Text;
    begin
        BuildXLSXBlob(TempBlob, BatchNumber, PSPReference, MerchantOrderRef, SettledAmount, FeeAmount);
        TempBlob.CreateInStream(BlobInStr);

        FileName := 'settlement_detail_batch_' + Format(BatchNumber) + '.xlsx';
        AFRecWebhookRequest.Init();
        AFRecWebhookRequest.ID := 0;
        AFRecWebhookRequest."Report Name" := CopyStr(FileName, 1, MaxStrLen(AFRecWebhookRequest."Report Name"));
        AFRecWebhookRequest."Report Type" := AFRecWebhookRequest."Report Type"::"Settlement details";
        AFRecWebhookRequest."Report Download URL" := _LocalFileLbl;
        AFRecWebhookRequest.Insert();

        AFRecWebhookRequest."Report Data".CreateOutStream(ReportOutStr);
        CopyStream(ReportOutStr, BlobInStr);
        AFRecWebhookRequest.Modify();
    end;

    local procedure InjectReportBlob(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer; PSPReference: Code[16]; MerchantOrderRef: Text; SettledAmount: Decimal; FeeAmount: Decimal)
    var
        TempBlob: Codeunit "Temp Blob";
        BlobInStr: InStream;
        ReportOutStr: OutStream;
    begin
        // Substitutes for the live HTTP download in tests by writing the XLSX blob directly into
        // the Webhook Request's Report Data field and flipping the URL to the local-upload marker.
        BuildXLSXBlob(TempBlob, BatchNumber, PSPReference, MerchantOrderRef, SettledAmount, FeeAmount);
        TempBlob.CreateInStream(BlobInStr);

        Clear(AFRecWebhookRequest."Report Data");
        AFRecWebhookRequest."Report Data".CreateOutStream(ReportOutStr);
        CopyStream(ReportOutStr, BlobInStr);
        AFRecWebhookRequest."Report Download URL" := _LocalFileLbl;
        AFRecWebhookRequest.Modify();
    end;

    local procedure BuildXLSXBlob(var TempBlob: Codeunit "Temp Blob"; BatchNumber: Integer; PSPReference: Code[16]; MerchantOrderRef: Text; SettledAmount: Decimal; FeeAmount: Decimal)
    var
        TempExcelBuf: Record "Excel Buffer" temporary;
        BlobOutStr: OutStream;
    begin
        WriteSettlementWorkbook(TempExcelBuf, BatchNumber, PSPReference, MerchantOrderRef, SettledAmount, FeeAmount);
        TempBlob.CreateOutStream(BlobOutStr);
        TempExcelBuf.SaveToStream(BlobOutStr, true);
    end;

    local procedure WriteSettlementWorkbook(var TempExcelBuf: Record "Excel Buffer" temporary; BatchNumber: Integer; PSPReference: Code[16]; MerchantOrderRef: Text; SettledAmount: Decimal; FeeAmount: Decimal)
    begin
        TempExcelBuf.DeleteAll();
        WriteHeaderRow(TempExcelBuf);
        WriteSettledRow(TempExcelBuf, 2, BatchNumber, PSPReference, MerchantOrderRef, SettledAmount, FeeAmount);
        WriteFeeRow(TempExcelBuf, 3, BatchNumber, MerchantOrderRef, FeeAmount);

        TempExcelBuf.CreateNewBook(_DataSheetLbl);
        TempExcelBuf.WriteSheet(_DataSheetLbl, CompanyName(), UserId());
        TempExcelBuf.CloseBook();
    end;

    local procedure WriteHeaderRow(var TempExcelBuf: Record "Excel Buffer" temporary)
    begin
        SetCell(TempExcelBuf, 1, 1, 'Company Account');
        SetCell(TempExcelBuf, 1, 2, 'Merchant Account');
        SetCell(TempExcelBuf, 1, 3, 'Psp Reference');
        SetCell(TempExcelBuf, 1, 4, 'Merchant Reference');
        SetCell(TempExcelBuf, 1, 5, 'Payment Method');
        SetCell(TempExcelBuf, 1, 6, 'Creation Date');
        SetCell(TempExcelBuf, 1, 7, 'TimeZone');
        SetCell(TempExcelBuf, 1, 8, 'Type');
        SetCell(TempExcelBuf, 1, 9, 'Modification Reference');
        SetCell(TempExcelBuf, 1, 10, 'Gross Currency');
        SetCell(TempExcelBuf, 1, 11, 'Gross Debit (GC)');
        SetCell(TempExcelBuf, 1, 12, 'Gross Credit (GC)');
        SetCell(TempExcelBuf, 1, 13, 'Exchange Rate');
        SetCell(TempExcelBuf, 1, 14, 'Net Currency');
        SetCell(TempExcelBuf, 1, 15, 'Net Debit (NC)');
        SetCell(TempExcelBuf, 1, 16, 'Net Credit (NC)');
        SetCell(TempExcelBuf, 1, 17, 'Commission (NC)');
        SetCell(TempExcelBuf, 1, 18, 'Markup (NC)');
        SetCell(TempExcelBuf, 1, 19, 'Payment Method Variant');
        SetCell(TempExcelBuf, 1, 20, 'Modification Merchant Reference');
        SetCell(TempExcelBuf, 1, 21, 'Batch Number');
        SetCell(TempExcelBuf, 1, 22, 'DCC Markup (NC)');
        SetCell(TempExcelBuf, 1, 23, 'Surcharge Amount');
        SetCell(TempExcelBuf, 1, 24, 'Merchant Order Reference');
        SetCell(TempExcelBuf, 1, 25, 'Scheme Fees (NC)');
        SetCell(TempExcelBuf, 1, 26, 'Interchange (NC)');
        SetCell(TempExcelBuf, 1, 27, 'Payment Fees (NC)');
        SetCell(TempExcelBuf, 1, 28, 'Creation Date (AMS)');
    end;

    local procedure WriteSettledRow(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer; BatchNumber: Integer; PSPReference: Code[16]; MerchantOrderRef: Text; SettledAmount: Decimal; FeeAmount: Decimal)
    begin
        SetCell(TempExcelBuf, RowNo, 1, _CompanyAccountLbl);
        SetCell(TempExcelBuf, RowNo, 2, _MerchantAccount);
        SetCell(TempExcelBuf, RowNo, 3, PSPReference);
        SetCell(TempExcelBuf, RowNo, 4, 'REF-' + PSPReference);
        SetCell(TempExcelBuf, RowNo, 5, 'mc');
        SetCell(TempExcelBuf, RowNo, 6, FormatDateTimeIso(CurrentDateTime()));
        SetCell(TempExcelBuf, RowNo, 7, 'CET');
        SetCell(TempExcelBuf, RowNo, 8, _SettledTypeLbl);
        SetCell(TempExcelBuf, RowNo, 9, '');
        SetCell(TempExcelBuf, RowNo, 10, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 11, '0');
        SetCell(TempExcelBuf, RowNo, 12, FormatDecimal(SettledAmount));
        SetCell(TempExcelBuf, RowNo, 13, '1');
        SetCell(TempExcelBuf, RowNo, 14, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 15, '0');
        SetCell(TempExcelBuf, RowNo, 16, FormatDecimal(SettledAmount - FeeAmount));
        SetCell(TempExcelBuf, RowNo, 17, '0');
        SetCell(TempExcelBuf, RowNo, 18, '0');
        SetCell(TempExcelBuf, RowNo, 19, 'mc_credit');
        SetCell(TempExcelBuf, RowNo, 20, '');
        SetCell(TempExcelBuf, RowNo, 21, Format(BatchNumber));
        SetCell(TempExcelBuf, RowNo, 22, '0');
        SetCell(TempExcelBuf, RowNo, 23, '0');
        SetCell(TempExcelBuf, RowNo, 24, MerchantOrderRef);
        SetCell(TempExcelBuf, RowNo, 25, '0');
        SetCell(TempExcelBuf, RowNo, 26, '0');
        SetCell(TempExcelBuf, RowNo, 27, FormatDecimal(FeeAmount));
        // Midday keeps the posting date on Today() after the import subtracts the Amsterdam offset, at any time the test runs.
        SetCell(TempExcelBuf, RowNo, 28, FormatDateTimeIso(CreateDateTime(Today(), 120000T)));
    end;

    local procedure WriteFeeRow(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer; BatchNumber: Integer; MerchantOrderRef: Text; FeeAmount: Decimal)
    var
        ModificationRef: Text;
    begin
        ModificationRef := 'fee-' + Format(BatchNumber);
        SetCell(TempExcelBuf, RowNo, 1, _CompanyAccountLbl);
        SetCell(TempExcelBuf, RowNo, 2, _MerchantAccount);
        SetCell(TempExcelBuf, RowNo, 3, '');
        SetCell(TempExcelBuf, RowNo, 4, 'FEEREF-' + Format(BatchNumber));
        SetCell(TempExcelBuf, RowNo, 5, 'mc');
        SetCell(TempExcelBuf, RowNo, 6, FormatDateTimeIso(CurrentDateTime()));
        SetCell(TempExcelBuf, RowNo, 7, 'CET');
        SetCell(TempExcelBuf, RowNo, 8, _FeeTypeLbl);
        SetCell(TempExcelBuf, RowNo, 9, ModificationRef);
        SetCell(TempExcelBuf, RowNo, 10, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 11, '0');
        SetCell(TempExcelBuf, RowNo, 12, '0');
        SetCell(TempExcelBuf, RowNo, 13, '1');
        SetCell(TempExcelBuf, RowNo, 14, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 15, FormatDecimal(FeeAmount));
        SetCell(TempExcelBuf, RowNo, 16, '0');
        SetCell(TempExcelBuf, RowNo, 17, '0');
        SetCell(TempExcelBuf, RowNo, 18, '0');
        SetCell(TempExcelBuf, RowNo, 19, '');
        SetCell(TempExcelBuf, RowNo, 20, '');
        SetCell(TempExcelBuf, RowNo, 21, Format(BatchNumber));
        SetCell(TempExcelBuf, RowNo, 22, '0');
        SetCell(TempExcelBuf, RowNo, 23, '0');
        SetCell(TempExcelBuf, RowNo, 24, MerchantOrderRef);
        SetCell(TempExcelBuf, RowNo, 25, '0');
        SetCell(TempExcelBuf, RowNo, 26, '0');
        SetCell(TempExcelBuf, RowNo, 27, FormatDecimal(FeeAmount));
        // Midday keeps the posting date on Today() after the import subtracts the Amsterdam offset, at any time the test runs.
        SetCell(TempExcelBuf, RowNo, 28, FormatDateTimeIso(CreateDateTime(Today(), 120000T)));
    end;

    local procedure BuildTwoJournalWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer; PSPReference: Code[16]; FirstType: Text; FirstDebit: Decimal; FirstCredit: Decimal; SecondType: Text; SecondDebit: Decimal; SecondCredit: Decimal)
    var
        TempExcelBuf: Record "Excel Buffer" temporary;
        TempBlob: Codeunit "Temp Blob";
        BlobInStr: InStream;
        BlobOutStr: OutStream;
    begin
        TempExcelBuf.DeleteAll();
        WriteHeaderRow(TempExcelBuf);
        WriteJournalRow(TempExcelBuf, 2, BatchNumber, PSPReference, FirstType, FirstDebit, FirstCredit);
        WriteJournalRow(TempExcelBuf, 3, BatchNumber, PSPReference, SecondType, SecondDebit, SecondCredit);
        TempExcelBuf.CreateNewBook(_DataSheetLbl);
        TempExcelBuf.WriteSheet(_DataSheetLbl, CompanyName(), UserId());
        TempExcelBuf.CloseBook();

        TempBlob.CreateOutStream(BlobOutStr);
        TempExcelBuf.SaveToStream(BlobOutStr, true);
        TempBlob.CreateInStream(BlobInStr);
        InitJournalWebhookRequest(AFRecWebhookRequest, BatchNumber, BlobInStr);
    end;

    local procedure InitJournalWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer; var BlobInStr: InStream)
    var
        ReportOutStr: OutStream;
        FileName: Text;
    begin
        FileName := 'settlement_detail_batch_' + Format(BatchNumber) + '.xlsx';
        AFRecWebhookRequest.Init();
        AFRecWebhookRequest.ID := 0;
        AFRecWebhookRequest."Report Name" := CopyStr(FileName, 1, MaxStrLen(AFRecWebhookRequest."Report Name"));
        AFRecWebhookRequest."Report Type" := AFRecWebhookRequest."Report Type"::"Settlement details";
        AFRecWebhookRequest."Report Download URL" := _LocalFileLbl;
        AFRecWebhookRequest.Insert();

        AFRecWebhookRequest."Report Data".CreateOutStream(ReportOutStr);
        CopyStream(ReportOutStr, BlobInStr);
        AFRecWebhookRequest.Modify();
    end;

    local procedure BuildJournalWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer; PSPReference: Code[16]; JournalType: Text; GrossDebit: Decimal; GrossCredit: Decimal; WithFeeRow: Boolean)
    var
        TempExcelBuf: Record "Excel Buffer" temporary;
        TempBlob: Codeunit "Temp Blob";
        BlobInStr: InStream;
        BlobOutStr: OutStream;
        ReportOutStr: OutStream;
        FileName: Text;
    begin
        TempExcelBuf.DeleteAll();
        WriteHeaderRow(TempExcelBuf);
        WriteJournalRow(TempExcelBuf, 2, BatchNumber, PSPReference, JournalType, GrossDebit, GrossCredit);
        // Its modification reference carries the batch number, so it is unique per report and always imports.
        if WithFeeRow then
            WriteFeeRow(TempExcelBuf, 3, BatchNumber, 'ORD-' + PSPReference, 1);
        TempExcelBuf.CreateNewBook(_DataSheetLbl);
        TempExcelBuf.WriteSheet(_DataSheetLbl, CompanyName(), UserId());
        TempExcelBuf.CloseBook();

        TempBlob.CreateOutStream(BlobOutStr);
        TempExcelBuf.SaveToStream(BlobOutStr, true);
        TempBlob.CreateInStream(BlobInStr);

        FileName := 'settlement_detail_batch_' + Format(BatchNumber) + '.xlsx';
        AFRecWebhookRequest.Init();
        AFRecWebhookRequest.ID := 0;
        AFRecWebhookRequest."Report Name" := CopyStr(FileName, 1, MaxStrLen(AFRecWebhookRequest."Report Name"));
        AFRecWebhookRequest."Report Type" := AFRecWebhookRequest."Report Type"::"Settlement details";
        AFRecWebhookRequest."Report Download URL" := _LocalFileLbl;
        AFRecWebhookRequest.Insert();

        AFRecWebhookRequest."Report Data".CreateOutStream(ReportOutStr);
        CopyStream(ReportOutStr, BlobInStr);
        AFRecWebhookRequest.Modify();
    end;

    local procedure WriteJournalRow(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer; BatchNumber: Integer; PSPReference: Code[16]; JournalType: Text; GrossDebit: Decimal; GrossCredit: Decimal)
    begin
        SetCell(TempExcelBuf, RowNo, 1, _CompanyAccountLbl);
        SetCell(TempExcelBuf, RowNo, 2, _MerchantAccount);
        SetCell(TempExcelBuf, RowNo, 3, PSPReference);
        SetCell(TempExcelBuf, RowNo, 4, 'REF-' + PSPReference);
        SetCell(TempExcelBuf, RowNo, 5, 'visa');
        SetCell(TempExcelBuf, RowNo, 6, FormatDateTimeIso(CurrentDateTime()));
        SetCell(TempExcelBuf, RowNo, 7, 'CET');
        SetCell(TempExcelBuf, RowNo, 8, JournalType);
        SetCell(TempExcelBuf, RowNo, 9, '');
        SetCell(TempExcelBuf, RowNo, 10, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 11, FormatDecimal(GrossDebit));
        SetCell(TempExcelBuf, RowNo, 12, FormatDecimal(GrossCredit));
        SetCell(TempExcelBuf, RowNo, 13, '1');
        SetCell(TempExcelBuf, RowNo, 14, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 15, FormatDecimal(GrossDebit));
        SetCell(TempExcelBuf, RowNo, 16, FormatDecimal(GrossCredit));
        SetCell(TempExcelBuf, RowNo, 17, '0');
        SetCell(TempExcelBuf, RowNo, 18, '0');
        SetCell(TempExcelBuf, RowNo, 19, 'visadebit');
        SetCell(TempExcelBuf, RowNo, 20, '');
        SetCell(TempExcelBuf, RowNo, 21, Format(BatchNumber));
        SetCell(TempExcelBuf, RowNo, 22, '0');
        SetCell(TempExcelBuf, RowNo, 23, '0');
        SetCell(TempExcelBuf, RowNo, 24, 'ORD-' + PSPReference);
        SetCell(TempExcelBuf, RowNo, 25, '0');
        SetCell(TempExcelBuf, RowNo, 26, '0');
        SetCell(TempExcelBuf, RowNo, 27, '0');
        // Midday keeps the posting date on Today() after the import subtracts the Amsterdam offset, at any time the test runs.
        SetCell(TempExcelBuf, RowNo, 28, FormatDateTimeIso(CreateDateTime(Today(), 120000T)));
    end;

    local procedure BuildDepositCorrectionWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer; NetCredit: Decimal)
    var
        TempExcelBuf: Record "Excel Buffer" temporary;
    begin
        WriteHeaderRow(TempExcelBuf);
        WriteSettledRow(TempExcelBuf, 2, BatchNumber, GenerateUniquePSPReference(), 'ORD-' + Format(BatchNumber), 100, 2);
        WriteAdjustmentRow(TempExcelBuf, 3, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, NetCredit);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempExcelBuf, BatchNumber);
    end;

    local procedure BuildIdenticalDepositCorrectionsWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; BatchNumber: Integer)
    var
        TempExcelBuf: Record "Excel Buffer" temporary;
    begin
        WriteHeaderRow(TempExcelBuf);
        WriteSettledRow(TempExcelBuf, 2, BatchNumber, GenerateUniquePSPReference(), 'ORD-' + Format(BatchNumber), 100, 2);
        WriteAdjustmentRow(TempExcelBuf, 3, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, 5000);
        WriteAdjustmentRow(TempExcelBuf, 4, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, 5000);
        WriteAdjustmentRow(TempExcelBuf, 5, BatchNumber, _DepositCorrectionTypeLbl, _DepositCorrectionReferenceLbl, 0, 7000);
        InitWebhookRequestFromWorkbook(AFRecWebhookRequest, TempExcelBuf, BatchNumber);
    end;

    local procedure InitWebhookRequestFromWorkbook(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; var TempExcelBuf: Record "Excel Buffer" temporary; BatchNumber: Integer)
    var
        TempBlob: Codeunit "Temp Blob";
        BlobInStr: InStream;
        BlobOutStr: OutStream;
    begin
        TempExcelBuf.CreateNewBook(_DataSheetLbl);
        TempExcelBuf.WriteSheet(_DataSheetLbl, CompanyName(), UserId());
        TempExcelBuf.CloseBook();

        TempBlob.CreateOutStream(BlobOutStr);
        TempExcelBuf.SaveToStream(BlobOutStr, true);
        TempBlob.CreateInStream(BlobInStr);
        InitJournalWebhookRequest(AFRecWebhookRequest, BatchNumber, BlobInStr);
    end;

    local procedure WriteAdjustmentRow(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer; BatchNumber: Integer; JournalType: Text; ModificationReference: Text; NetDebit: Decimal; NetCredit: Decimal)
    begin
        // As in a real report, a row without a PSP reference leaves the payment and gross amount columns empty.
        SetCell(TempExcelBuf, RowNo, 1, _CompanyAccountLbl);
        SetCell(TempExcelBuf, RowNo, 2, _MerchantAccount);
        SetCell(TempExcelBuf, RowNo, 8, JournalType);
        SetCell(TempExcelBuf, RowNo, 9, ModificationReference);
        SetCell(TempExcelBuf, RowNo, 14, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 15, FormatDecimal(NetDebit));
        SetCell(TempExcelBuf, RowNo, 16, FormatDecimal(NetCredit));
        SetCell(TempExcelBuf, RowNo, 21, Format(BatchNumber));
        SetCell(TempExcelBuf, RowNo, 28, FormatDateTimeIso(CreateDateTime(Today(), 120000T)));
    end;

    local procedure SetCell(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer; ColNo: Integer; CellValue: Text)
    begin
        TempExcelBuf.Init();
        TempExcelBuf.Validate("Row No.", RowNo);
        TempExcelBuf.Validate("Column No.", ColNo);
        TempExcelBuf."Cell Value as Text" := CopyStr(CellValue, 1, MaxStrLen(TempExcelBuf."Cell Value as Text"));
        TempExcelBuf."Cell Type" := TempExcelBuf."Cell Type"::Text;
        TempExcelBuf.Insert();
    end;

    local procedure FormatDecimal(Value: Decimal): Text
    begin
        exit(Format(Value, 0, '<Sign><Integer><Decimals><Comma,.>'));
    end;

    local procedure FormatDateTimeIso(Value: DateTime): Text
    begin
        // The import only requires the cell to be parseable into a DateTime; ISO works.
        exit(Format(Value, 0, 9));
    end;

    local procedure BuildExternalWebhookRequest(var AFRecWebhookRequest: Record "NPR AF Rec. Webhook Request"; MerchantAccount: Text[80]; PSPReference: Code[16]; SettledAmount: Decimal; ReportDownloadURL: Text)
    var
        TempExcelBuf: Record "Excel Buffer" temporary;
        TempBlob: Codeunit "Temp Blob";
        BlobInStr: InStream;
        BlobOutStr: OutStream;
        ReportOutStr: OutStream;
        FileName: Text;
    begin
        // The report type is derived from the file name, exactly as for a real External Settlement detail report
        FileName := 'external_settlement_detail_report_' + Format(GenerateUniqueBatchNumber()) + '.xlsx';
        AFRecWebhookRequest.Init();
        AFRecWebhookRequest.ID := 0;
        AFRecWebhookRequest.Validate("Report Name", CopyStr(FileName, 1, MaxStrLen(AFRecWebhookRequest."Report Name")));
        AFRecWebhookRequest.TestField("Report Type", AFRecWebhookRequest."Report Type"::"External Settlement detail (C)");
        AFRecWebhookRequest."Report Download URL" := CopyStr(ReportDownloadURL, 1, MaxStrLen(AFRecWebhookRequest."Report Download URL"));
        AFRecWebhookRequest.Insert();

        // Only a local file carries its report data; any other URL would have to be downloaded
        if ReportDownloadURL <> _LocalFileLbl then
            exit;

        WriteExternalSettlementWorkbook(TempExcelBuf, MerchantAccount, PSPReference, SettledAmount);
        TempBlob.CreateOutStream(BlobOutStr);
        TempExcelBuf.SaveToStream(BlobOutStr, true);
        TempBlob.CreateInStream(BlobInStr);

        AFRecWebhookRequest."Report Data".CreateOutStream(ReportOutStr);
        CopyStream(ReportOutStr, BlobInStr);
        AFRecWebhookRequest.Modify();
    end;

    local procedure RemoteExternalReportURL(): Text
    begin
        // Unreachable in tests: any code path that tries to download the report fails with a different error
        exit('https://test.invalid/reports/download/MerchantAccount/external_settlement_detail_report.xlsx');
    end;

    local procedure WriteExternalSettlementWorkbook(var TempExcelBuf: Record "Excel Buffer" temporary; MerchantAccount: Text[80]; PSPReference: Code[16]; SettledAmount: Decimal)
    begin
        // External Settlement detail (C) layout: report metadata on top, column headers on row 4, data from row 5
        TempExcelBuf.DeleteAll();
        SetCell(TempExcelBuf, 1, 1, 'External Settlement Detail Report');
        WriteExternalHeaderRow(TempExcelBuf, 4);
        WriteExternalSettledRow(TempExcelBuf, 5, MerchantAccount, PSPReference, SettledAmount);

        TempExcelBuf.CreateNewBook(_DataSheetLbl);
        TempExcelBuf.WriteSheet(_DataSheetLbl, CompanyName(), UserId());
        TempExcelBuf.CloseBook();
    end;

    local procedure WriteExternalHeaderRow(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer)
    begin
        SetCell(TempExcelBuf, RowNo, 1, 'Company Account');
        SetCell(TempExcelBuf, RowNo, 2, 'Merchant Account');
        SetCell(TempExcelBuf, RowNo, 3, 'Psp Reference');
        SetCell(TempExcelBuf, RowNo, 4, 'Merchant Reference');
        SetCell(TempExcelBuf, RowNo, 5, 'Payment Method');
        SetCell(TempExcelBuf, RowNo, 6, 'Creation Date');
        SetCell(TempExcelBuf, RowNo, 7, 'TimeZone');
        SetCell(TempExcelBuf, RowNo, 8, 'Type');
        SetCell(TempExcelBuf, RowNo, 9, 'Modification Reference');
        SetCell(TempExcelBuf, RowNo, 10, 'Gross Currency');
        SetCell(TempExcelBuf, RowNo, 11, 'Gross Debit (GC)');
        SetCell(TempExcelBuf, RowNo, 12, 'Gross Credit (GC)');
        SetCell(TempExcelBuf, RowNo, 13, 'Exchange Rate');
        SetCell(TempExcelBuf, RowNo, 14, 'Net Currency');
        SetCell(TempExcelBuf, RowNo, 15, 'Net Debit (NC)');
        SetCell(TempExcelBuf, RowNo, 16, 'Net Credit (NC)');
        SetCell(TempExcelBuf, RowNo, 17, 'Commission (NC)');
        SetCell(TempExcelBuf, RowNo, 18, 'Markup (NC)');
        SetCell(TempExcelBuf, RowNo, 19, 'Payment Method Variant');
        SetCell(TempExcelBuf, RowNo, 20, 'Modification Merchant Reference');
        SetCell(TempExcelBuf, RowNo, 21, 'Merchant Order Reference');
        SetCell(TempExcelBuf, RowNo, 22, 'Scheme Fees (NC)');
        SetCell(TempExcelBuf, RowNo, 23, 'Interchange (NC)');
    end;

    local procedure WriteExternalSettledRow(var TempExcelBuf: Record "Excel Buffer" temporary; RowNo: Integer; MerchantAccount: Text[80]; PSPReference: Code[16]; SettledAmount: Decimal)
    begin
        SetCell(TempExcelBuf, RowNo, 1, _CompanyAccountLbl);
        SetCell(TempExcelBuf, RowNo, 2, MerchantAccount);
        SetCell(TempExcelBuf, RowNo, 3, PSPReference);
        SetCell(TempExcelBuf, RowNo, 4, 'REF-' + PSPReference);
        SetCell(TempExcelBuf, RowNo, 5, 'mc');
        SetCell(TempExcelBuf, RowNo, 6, FormatDateTimeIso(CurrentDateTime()));
        SetCell(TempExcelBuf, RowNo, 7, 'UTC');
        SetCell(TempExcelBuf, RowNo, 8, _SettledTypeLbl);
        SetCell(TempExcelBuf, RowNo, 9, '');
        SetCell(TempExcelBuf, RowNo, 10, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 11, '0');
        SetCell(TempExcelBuf, RowNo, 12, FormatDecimal(SettledAmount));
        SetCell(TempExcelBuf, RowNo, 13, '1');
        SetCell(TempExcelBuf, RowNo, 14, _NetCurrency);
        SetCell(TempExcelBuf, RowNo, 15, '0');
        SetCell(TempExcelBuf, RowNo, 16, FormatDecimal(SettledAmount));
        SetCell(TempExcelBuf, RowNo, 17, '0');
        SetCell(TempExcelBuf, RowNo, 18, '0');
        SetCell(TempExcelBuf, RowNo, 19, 'mc_credit');
        SetCell(TempExcelBuf, RowNo, 20, '');
        SetCell(TempExcelBuf, RowNo, 21, 'ORD-' + PSPReference);
        SetCell(TempExcelBuf, RowNo, 22, '0');
        SetCell(TempExcelBuf, RowNo, 23, '0');
    end;

    #endregion

    #region [External Settlement feature flag helpers]

    local procedure SetExternalSettlementFlag(Enabled: Boolean) PreviousValue: Boolean
    var
        AdyenManagement: Codeunit "NPR Adyen Management";
    begin
        PreviousValue := AdyenManagement.ExternalSettlementReconEnabled();
        _LibraryFeatureFlags.SetFeatureFlag(AdyenManagement.ExternalSettlementReconFeatureFlag(), Enabled);
    end;

    local procedure CreateExternalReconHeader(var ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr")
    var
        DedicatedMerchantSetup: Record "NPR Adyen Merchant Setup";
    begin
        // An External Settlement detail document as created before the path was hidden: Batch Number is always 0
        CreateReconHeaderForMerchantAndCurrency(ReconciliationHeader, CreateDedicatedMerchant(DedicatedMerchantSetup), _NetCurrency);
        ReconciliationHeader."Document Type" := ReconciliationHeader."Document Type"::"External Settlement detail (C)";
        ReconciliationHeader."Batch Number" := 0;
        ReconciliationHeader.Modify();
    end;

    local procedure DocumentSkipLoggedFor(AfterLogId: Integer; LogType: Enum "NPR Adyen Rec. Log Type"; ReconciliationHeader: Record "NPR Adyen Reconciliation Hdr"): Boolean
    var
        ReconciliationLog: Record "NPR Adyen Reconciliation Log";
    begin
        // The skip log names the document and its unsupported Document Type; the Type tells which operation wrote it
        ReconciliationLog.SetFilter(ID, '>%1', AfterLogId);
        ReconciliationLog.SetRange(Type, LogType);
        ReconciliationLog.SetRange(Success, false);
        if not ReconciliationLog.FindSet() then
            exit;
        repeat
            if (StrPos(ReconciliationLog.Description, ReconciliationHeader."Document No.") > 0) and
               (StrPos(ReconciliationLog.Description, Format(ReconciliationHeader."Document Type")) > 0)
            then
                exit(true);
        until ReconciliationLog.Next() = 0;
    end;

    local procedure AssertReportTypeNotSupportedError(ReportName: Text)
    begin
        _Assert.IsTrue(StrPos(GetLastErrorText(), Format(Enum::"NPR Adyen Report Type"::"External Settlement detail (C)")) > 0, 'Expected the External Settlement detail report type to be rejected, got: ' + GetLastErrorText());
        _Assert.IsTrue(StrPos(GetLastErrorText(), ReportName) > 0, 'Expected the rejected report name in the error, got: ' + GetLastErrorText());
    end;

    local procedure AssertDocumentTypeNotSupportedError(DocumentNo: Code[20])
    begin
        _Assert.IsTrue(StrPos(GetLastErrorText(), Format(Enum::"NPR Adyen Report Type"::"External Settlement detail (C)")) > 0, 'Expected the External Settlement detail document type to be rejected, got: ' + GetLastErrorText());
        _Assert.IsTrue(StrPos(GetLastErrorText(), DocumentNo) > 0, 'Expected the rejected document no. in the error, got: ' + GetLastErrorText());
    end;

    #endregion

    #region [Webhook JSON builders]

    local procedure InitAdyenWebhookRecord(var AdyenWebhook: Record "NPR Adyen Webhook"; WebhookReference: Code[80]; ReportURL: Text; PSPReference: Code[16])
    var
        WebhookOutStream: OutStream;
        WebhookJsonText: Text;
    begin
        WebhookJsonText := BuildReportReadyWebhookContent(ReportURL, PSPReference);

        AdyenWebhook.Init();
        AdyenWebhook."Entry No." := 0;
        AdyenWebhook."Event Code" := AdyenWebhook."Event Code"::REPORT_AVAILABLE;
        AdyenWebhook."Webhook Type" := AdyenWebhook."Webhook Type"::Reconciliation;
        AdyenWebhook.Status := AdyenWebhook.Status::New;
        AdyenWebhook.Success := true;
        AdyenWebhook.Live := false;
        AdyenWebhook."Event Date" := CurrentDateTime();
        AdyenWebhook."Merchant Account Name" := _MerchantAccount;
        AdyenWebhook."PSP Reference" := PSPReference;
        AdyenWebhook."Webhook Reference" := WebhookReference;
        AdyenWebhook."Webhook Data".CreateOutStream(WebhookOutStream, TextEncoding::UTF8);
        WebhookOutStream.WriteText(WebhookJsonText);
        AdyenWebhook.Insert();
    end;

    local procedure BuildReportReadyWebhookContent(ReportURL: Text; PSPReference: Code[16]) WebhookJson: Text
    var
        RootObject: JsonObject;
        NotificationItemWrapper: JsonObject;
        NotificationRequestItem: JsonObject;
        NotificationItems: JsonArray;
    begin
        // Shape mirrors what NPR Adyen Process Report Ready expects to find in the Webhook Data blob:
        //   { "live": ..., "notificationItems": [ { "NotificationRequestItem": { "reason": <url>, "pspReference": <ref> } } ] }
        NotificationRequestItem.Add('reason', ReportURL);
        NotificationRequestItem.Add('pspReference', PSPReference);
        NotificationItemWrapper.Add('NotificationRequestItem', NotificationRequestItem);
        NotificationItems.Add(NotificationItemWrapper);
        RootObject.Add('live', false);
        RootObject.Add('notificationItems', NotificationItems);
        RootObject.WriteTo(WebhookJson);
    end;

    #endregion

    #region [Handlers]

    [MessageHandler]
    procedure MessageHandler(Message: Text[1024])
    begin
        // Swallows UI messages raised by procedures we test (e.g. ReversePostings emits Message(...)).
    end;

    #endregion
}
