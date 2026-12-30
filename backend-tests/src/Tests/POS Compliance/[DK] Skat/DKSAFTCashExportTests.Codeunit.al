codeunit 85488 "NPR DK SAF-T Cash Export Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _LibraryDKFiscal: Codeunit "NPR Library DK Fiscal";
        _LibraryERM: Codeunit "Library - ERM";
        _LibraryInventory: Codeunit "NPR Library - Inventory";
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LibraryUtility: Codeunit "Library - Utility";
        _ConfirmReplies: List of [Boolean];
        _ExpectedConfirmQuestions: List of [Text];
        _LastMessage: Text;
        _DeleteExportQstTxt: Label 'Do you want to delete the export entry?', Locked = true;
        _GenerateImmediatelyQstTxt: Label 'did not schedule the SAF-T file generation', Locked = true;
        _RestartCompletedExportQstTxt: Label 'restart the export to get a new SAF-T file', Locked = true;
        _SAFTNamespaceTxt: Label 'urn:StandardAuditFile-Taxation-CashRegister:DK', Locked = true;
        _BaseDate: Date;
        _TestDate: Date;
        _TestDateNo: Integer;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportOverMultipleMonthsProducesOneCompleteXmlFile()
    var
        Item: Record Item;
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        Root: XmlElement;
        Nodes: XmlNodeList;
        StartingDate: Date;
        EndingDate: Date;
    begin
        // [SCENARIO] SKAT technical description v2.0 requires one complete XML file for the requested period.
        Initialize();

        // [GIVEN] A POS unit with fiscal cash transactions in two different months and an item in master data
        StartingDate := DMY2Date(1, 1, Date2DMY(WorkDate(), 3) - 31);
        EndingDate := CalcDate('<CM+1M>', StartingDate);
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", StartingDate + 4, 'DKFISC-1', 125);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", EndingDate - 2, 'DKFISC-2', 250);
        _LibraryInventory.CreateItem(Item);
        CreateExportHeader(SAFTExportHeader, StartingDate, EndingDate, false);

        // [WHEN] The export is run in the foreground and the user confirms immediate generation
        EnqueueConfirm(_GenerateImmediatelyQstTxt, true);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] Exactly one export line exists and the export completed
        SAFTExportHeader.Find();
        _Assert.AreEqual(SAFTExportHeader.Status::Completed, SAFTExportHeader.Status, 'The export must complete.');
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        _Assert.AreEqual(1, SAFTExportLine.Count(), 'The export must produce exactly one SAF-T file.');
        SAFTExportLine.FindFirst();
        _Assert.AreEqual(SAFTExportLine.Status::Completed, SAFTExportLine.Status, 'The export line must complete.');
        _Assert.AreEqual(StartingDate, SAFTExportLine."Starting Date", 'The single file must start on the requested starting date.');
        _Assert.AreEqual(EndingDate, SAFTExportLine."Ending Date", 'The single file must end on the requested ending date.');

        // [THEN] The file holds header, master data and both months' transactions in one auditfile document
        ReadExportedXml(SAFTExportLine, Document, NamespaceManager);
        Document.GetRoot(Root);
        _Assert.AreEqual('auditfile', Root.LocalName(), 'The root element must be auditfile.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:header'), 'The file must contain one header.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company'), 'The file must contain one company.');
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']', Item."No.")),
            'Master data (articles) must be in the same file as the transactions.');

        Document.SelectNodes(
            StrSubstNo('/s:auditfile/s:company/s:location/s:cashregister[s:registerID=''%1'']/s:cashtransaction/s:transID', POSUnit."No."),
            NamespaceManager, Nodes);
        _Assert.AreEqual(2, Nodes.Count(), 'Transactions from both months must be in the same file.');
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '//s:cashtransaction[s:transID=''DKFISC-1'']'), 'The first month transaction must be exported.');
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '//s:cashtransaction[s:transID=''DKFISC-2'']'), 'The second month transaction must be exported.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartingLegacySplitExportReplacesFilesWithOneFile()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
    begin
        // [SCENARIO] An export generated by the old logic (master data + per-month files) is regenerated as one file.
        Initialize();

        // [GIVEN] A completed export with three legacy lines
        CreateLegacySplitExport(SAFTExportHeader, 3);

        // [WHEN] The export is restarted and the user confirms both the restart and immediate generation
        EnqueueConfirm(_RestartCompletedExportQstTxt, true);
        EnqueueConfirm(_GenerateImmediatelyQstTxt, true);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] Only one line remains and it holds a generated file
        VerifySingleGeneratedFile(SAFTExportHeader, 'Restarting must replace the split files with one SAF-T file.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DownloadOfLegacySplitExportIsRefused()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
    begin
        // [SCENARIO] Split files from the old logic cannot be downloaded, because SKAT does not accept them.
        Initialize();

        // [GIVEN] A completed export with two legacy lines
        CreateLegacySplitExport(SAFTExportHeader, 2);

        // [WHEN] The file is downloaded
        asserterror SAFTExportMgt.DownloadSAFTFile(SAFTExportHeader);

        // [THEN] The user is told to restart the export
        _Assert.ExpectedError('Restart the export to generate a single SAF-T file.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DownloadOfLegacyMasterDataOnlyExportIsRefused()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
    begin
        // [SCENARIO] An old split export over a period without POS entries has only the master-data line. It is not a complete journal.
        Initialize();

        // [GIVEN] A completed export with only the legacy master-data line
        CreateLegacySplitExport(SAFTExportHeader, 1);

        // [WHEN] The file is downloaded
        asserterror SAFTExportMgt.DownloadSAFTFile(SAFTExportHeader);

        // [THEN] The user is told the export holds only master data and must be restarted
        _Assert.ExpectedError('contains only master data');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartActionOnLegacyDownloadErrorRegeneratesOneFile()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
        RestartError: ErrorInfo;
    begin
        // [SCENARIO] The Restart export action on the legacy download error regenerates the export as one file.
        Initialize();

        // [GIVEN] A completed export with two legacy lines, and the error raised when downloading it
        CreateLegacySplitExport(SAFTExportHeader, 2);
        RestartError.RecordId := SAFTExportHeader.RecordId();

        // [WHEN] The user chooses the Restart export action and confirms both questions
        EnqueueConfirm(_RestartCompletedExportQstTxt, true);
        EnqueueConfirm(_GenerateImmediatelyQstTxt, true);
        SAFTExportMgt.RestartExportFromErrorInfo(RestartError);

        // [THEN] The export now holds one generated file
        VerifySingleGeneratedFile(SAFTExportHeader, 'The Restart export action must regenerate the export as one SAF-T file.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DownloadWithoutGeneratedFileIsRefused()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
    begin
        // [SCENARIO] Downloading before the file is generated gives a clear error.
        Initialize();

        // [GIVEN] An export that was never started
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);

        // [WHEN] The file is downloaded
        asserterror SAFTExportMgt.DownloadSAFTFile(SAFTExportHeader);

        // [THEN] No file is available
        _Assert.ExpectedError('No SAF-T file has been generated.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DecliningToDeleteAnExportInProgressKeepsTheExportAndItsTask()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        // [SCENARIO] Declining the deletion of an export that is in progress leaves the header, its line and its scheduled task untouched.
        Initialize();

        // [GIVEN] An export in progress with a scheduled background task
        CreateExportInProgress(SAFTExportHeader, SAFTExportLine);

        // [WHEN] The export is deleted and the user declines the confirmation
        EnqueueConfirm(_DeleteExportQstTxt, false);
        asserterror SAFTExportHeader.Delete(true);

        // [THEN] The deletion stops without an error message
        _Assert.AreEqual('', GetLastErrorText(), 'Declining the deletion must not show an error.');
        AssertAllConfirmsRaised();

        // [THEN] The header, the line and the task are kept
        _Assert.IsTrue(SAFTExportHeader.Find(), 'The export header must be kept.');
        _Assert.AreEqual(SAFTExportHeader.Status::"In Progress", SAFTExportHeader.Status, 'The export must stay in progress.');
        _Assert.IsTrue(SAFTExportLine.Find(), 'The export line must be kept.');
        _Assert.AreEqual(SAFTExportLine.Status::"In Progress", SAFTExportLine.Status, 'The export line must stay in progress.');
        _Assert.IsTrue(TaskScheduler.TaskExists(SAFTExportLine."Task ID"), 'The scheduled task must be kept.');

        // [CLEANUP]
        TaskScheduler.CancelTask(SAFTExportLine."Task ID");
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DecliningToDeleteACompletedExportKeepsTheExportAndItsFile()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        // [SCENARIO] Declining the deletion of a completed export leaves the header and the generated file untouched.
        Initialize();

        // [GIVEN] A completed export with a generated file
        CreateLegacySplitExport(SAFTExportHeader, 1);
        Commit();

        // [WHEN] The export is deleted and the user declines the confirmation
        EnqueueConfirm(_DeleteExportQstTxt, false);
        asserterror SAFTExportHeader.Delete(true);

        // [THEN] The deletion stops without an error message
        _Assert.AreEqual('', GetLastErrorText(), 'Declining the deletion must not show an error.');
        AssertAllConfirmsRaised();

        // [THEN] The header and the file are kept
        _Assert.IsTrue(SAFTExportHeader.Find(), 'The export header must be kept.');
        SAFTExportLine.SetAutoCalcFields("SAF-T File");
        _Assert.IsTrue(SAFTExportLine.Get(SAFTExportHeader.ID, 1), 'The export line must be kept.');
        _Assert.IsTrue(SAFTExportLine."SAF-T File".HasValue(), 'The generated file must be kept.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ConfirmingToDeleteAnExportInProgressRemovesTheExportAndItsTask()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        TaskID: Guid;
    begin
        // [SCENARIO] Confirming the deletion of an export that is in progress deletes the header and its line and cancels its scheduled task.
        Initialize();

        // [GIVEN] An export in progress with a scheduled background task
        CreateExportInProgress(SAFTExportHeader, SAFTExportLine);
        TaskID := SAFTExportLine."Task ID";

        // [WHEN] The export is deleted and the user confirms
        EnqueueConfirm(_DeleteExportQstTxt, true);
        SAFTExportHeader.Delete(true);

        // [THEN] The header, the line and the task are gone
        AssertAllConfirmsRaised();
        _Assert.IsFalse(SAFTExportHeader.Find(), 'The export header must be deleted.');
        _Assert.IsFalse(SAFTExportLine.Find(), 'The export line must be deleted.');
        _Assert.IsFalse(TaskScheduler.TaskExists(TaskID), 'The scheduled task must be cancelled.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeletingAFailedExportNeedsNoConfirmation()
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        // [SCENARIO] An export that is neither in progress nor completed is deleted with its lines without asking the user.
        Initialize();

        // [GIVEN] A failed export with a line
        CreateLegacySplitExport(SAFTExportHeader, 1);
        SAFTExportHeader.Status := SAFTExportHeader.Status::Failed;
        SAFTExportHeader.Modify();

        // [WHEN] The export is deleted
        SAFTExportHeader.Delete(true);

        // [THEN] The header and the line are gone and no confirmation was raised
        _Assert.IsFalse(SAFTExportHeader.Find(), 'The export header must be deleted.');
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        _Assert.IsTrue(SAFTExportLine.IsEmpty(), 'The export line must be deleted.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesSignedBeforeAndAfterACertificateChangeCarryTheirOwnCertificate()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        NewPOSEntry: Record "NPR POS Entry";
        OldPOSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] COM-2000: SKAT verifies each signature with the public key in its own certificateData (digital-signature guide v1.5.2, sections 1.5.2 and 2.4.2).
        // A sale signed before the signing certificate was replaced was exported without certificateData.
        Initialize();

        // [GIVEN] A sale signed with the first certificate, which is archived before a new signing certificate is uploaded, and a sale signed with the new certificate
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, OldPOSEntry, 'DKCT-ROT-OLD');
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();
        EnqueueConfirm('2048-bit RSA key', true);
        DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert());
        CreateSignedFiscalSale(POSUnit, NewPOSEntry, 'DKCT-ROT-NEW');

        // [WHEN] The SAF-T file is exported for the period with both sales, and no warning is expected before it
        RunExport(Document, NamespaceManager);

        // [THEN] Each sale carries the public certificate it was signed with
        _Assert.AreEqual(
            PEMCertificate(_LibraryDKFiscal.GetRSA3072TestCertPublicDER()), CertificateDataWithoutLineBreaks(Document, NamespaceManager, OldPOSEntry),
            'The sale signed before the certificate change must carry the certificate it was signed with.');
        _Assert.AreEqual(
            PEMCertificate(_LibraryDKFiscal.GetRSA2048TestCertPublicDER()), CertificateDataWithoutLineBreaks(Document, NamespaceManager, NewPOSEntry),
            'The sale signed after the certificate change must carry the new certificate.');

        AssertAllConfirmsRaised();

        // Later tests in this codeunit export sales signed with the original certificate.
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();
        DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA3072TestCert());
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DirectSaleIsSignedWithTheExportedDateAndTime()
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] COM-1676: the signed date and time of a direct sale are the strings in transDate and transTime, because Skattestyrelsen recomputes the signature from the SAF-T file.
        VerifyExportedDateAndTimeAreSigned('DKDT-DIRECT', POSAuditLog."Action Type"::DIRECT_SALE_END, 090807T, '09:08:07');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleIsSignedWithTheExportedDateAndTime()
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] COM-1676: the signed date and time of a credit sale are the strings in transDate and transTime.
        VerifyExportedDateAndTimeAreSigned('DKDT-CREDIT', POSAuditLog."Action Type"::CREDIT_SALE_END, 235958T, '23:59:58');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure MillisecondsAreLeftOutOfTheSignedAndExportedTime()
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] COM-1676: the POS stores the sale time with milliseconds. The signature guide defines transTime as hh:mm:ss, so both the signed and the exported time leave them out.
        VerifyExportedDateAndTimeAreSigned('DKDT-MILLISEC', POSAuditLog."Action Type"::DIRECT_SALE_END, 174501.987T, '17:45:01');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UploadOverACertificateThatIsNotArchivedIsRefused()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] COM-2000: uploading a new certificate overwrites the old one, so the old one must be archived first or its sales are exported without certificateData.
        Initialize();

        // [GIVEN] A signing certificate that is not archived
        CreateDKAuditSetup(POSUnit);

        // [WHEN] Another certificate is uploaded
        EnqueueConfirm('2048-bit RSA key', true);
        asserterror DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert());

        // [THEN] The upload is refused and the current certificate stays in the setup
        _Assert.ExpectedError('is not archived');
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'The current certificate must not be replaced.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordOfACertificateThatIsNotArchivedCannotBeChanged()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-2000: the password is the only way to open the stored certificate, so it cannot change before the certificate is archived.
        Initialize();

        // [GIVEN] A signing certificate that is not archived
        CreateDKAuditSetup(POSUnit);

        // [WHEN] The password is changed
        DKFiscalizationSetup.Get();
        asserterror DKFiscalizationSetup.Validate("Signing Certificate Password", 'NewPassword');

        // [THEN] The change is refused
        _Assert.ExpectedError('is not archived');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordOfAnArchivedCertificateCanBeChanged()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-2000: once the certificate is archived, the password for the next certificate can be entered.
        Initialize();

        // [GIVEN] An archived signing certificate
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();

        // [WHEN] The password is changed
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.Validate("Signing Certificate Password", 'NewPassword');
        DKFiscalizationSetup.Modify();

        // [THEN] The new password is kept
        DKFiscalizationSetup.Get();
        _Assert.AreEqual('NewPassword', DKFiscalizationSetup."Signing Certificate Password", 'The password must change once the certificate is archived.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardFinishIsEnabledWhenEveryStepIsFilledIn()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: the DK wizard can be finished once fiscalization is enabled, a signing certificate is uploaded and the SAF-T sender and contact are set.
        Initialize();

        // [GIVEN] Fiscalization enabled with a signing certificate, and the SAF-T sender and contact set
        CreateDKAuditSetup(POSUnit);
        SetSAFTSenderAndContact();

        // [WHEN] The wizard is advanced to its last step, the saved setup is changed behind it, and the wizard is finished
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled when every step is filled in.');
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Enable DK Fiscal" := false;
        DKFiscalizationSetup."SAF-T Audit File Sender" := 'CHANGEDSENDER';
        DKFiscalizationSetup."SAF-T Contact No." := 'CHANGEDCONTACT';
        DKFiscalizationSetup.Modify();
        Wizard.ActionFinish.Invoke();

        // [THEN] Finishing saves the values held by the wizard's steps, and keeps the certificate
        DKFiscalizationSetup.Get();
        _Assert.IsTrue(DKFiscalizationSetup."Enable DK Fiscal", 'Finishing the wizard must save Enable DK Fiscal from its step.');
        _Assert.AreEqual('DKSAFTSENDER', DKFiscalizationSetup."SAF-T Audit File Sender", 'Finishing the wizard must save the SAF-T sender from its step.');
        _Assert.AreEqual('DKSAFTCONTACT', DKFiscalizationSetup."SAF-T Contact No.", 'Finishing the wizard must save the SAF-T contact from its step.');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'Finishing the wizard must keep the signing certificate.');
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), DKFiscalizationSetup."Signing Certificate Password", 'Finishing the wizard must keep the certificate password.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardFinishThatEnablesDKFiscalTurnsOnTheDKApplicationArea()
    var
        ApplicationAreaSetup: Record "Application Area Setup";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: finishing the DK wizard with fiscalization enabled shows the DK pages, as closing DK Fiscalization Setup does.
        Initialize();

        // [GIVEN] Every wizard step filled in, and the DK application area turned off for the company
        CreateDKAuditSetup(POSUnit);
        SetSAFTSenderAndContact();
        ApplicationAreaSetup.Init();
        ApplicationAreaSetup."Company Name" := CopyStr(CompanyName(), 1, MaxStrLen(ApplicationAreaSetup."Company Name"));
        ApplicationAreaSetup."NPR DK Fiscal" := false;
        if not ApplicationAreaSetup.Insert() then
            ApplicationAreaSetup.Modify();

        // [WHEN] The wizard reaches its last step, fiscalization is disabled behind it, and the wizard is finished with fiscalization enabled on its step
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Enable DK Fiscal" := false;
        DKFiscalizationSetup.Modify();
        Wizard.ActionFinish.Invoke();

        // [THEN] The DK application area is turned on
        ApplicationAreaSetup.Get(CompanyName(), '', '');
        _Assert.IsTrue(ApplicationAreaSetup."NPR DK Fiscal", 'Finishing the wizard with fiscalization enabled must turn on the DK application area.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordThatOpensTheStoredCertificateIsSavedAsACorrection()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-2000 review: a corrected password that opens the stored certificate is saved, so signing works again without uploading the certificate again.
        Initialize();

        // [GIVEN] A signing certificate stored with a password that does not open it
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] The correct password is saved as a correction
        DKFiscalizationSetup.Get();
        _Assert.IsTrue(DKFiscalizationSetup.SaveSigningCertificatePasswordCorrection(_LibraryDKFiscal.GetTestCertPassword()), 'A password that opens the stored certificate must be saved.');

        // [THEN] The stored password is the one that opens the certificate
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), DKFiscalizationSetup."Signing Certificate Password", 'The corrected password must be stored.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardFinishIsEnabledAfterTheFirstCertificateIsUploadedOnItsStep()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: a certificate uploaded on the wizard's certificate step counts for the last step, without going back to the certificate step.
        Initialize();

        // [GIVEN] Fiscalization enabled with the certificate password saved but no certificate, the SAF-T setup filled in, and the wizard on its certificate step
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        _LibraryDKFiscal.EnableDKAuditWithoutCertificate(POSUnit);
        SetSAFTSenderAndContact();
        OpenDKWizardOnCertificateStep(Wizard);

        // [WHEN] The first certificate is uploaded and the wizard is advanced to its last step
        // al-runner cannot show the file dialog of the Upload Certificate action, so the certificate is stored the way the action stores it once a file is chosen.
        DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA3072TestCert(), _LibraryDKFiscal.GetTestCertPassword());
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();

        // [THEN] Finish is enabled
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled after the certificate is uploaded on the certificate step.');
        Wizard.Close();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordCanBeChangedAfterConfirmingThatAnUnreadableCertificateIsNotArchived()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-2000: a stored certificate that the stored password cannot open cannot be archived, so the user is not locked out of the setup after confirming.
        Initialize();

        // [GIVEN] A signing certificate stored with a password that does not open it
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] Another password that does not open the certificate either is entered, and the user confirms that the certificate cannot be archived
        DKFiscalizationSetup.Get();
        EnqueueConfirm('cannot be archived', true);
        DKFiscalizationSetup.Validate("Signing Certificate Password", 'AnotherWrongPassword');
        DKFiscalizationSetup.Modify();

        // [THEN] The password is changed
        AssertAllConfirmsRaised();
        DKFiscalizationSetup.Get();
        _Assert.AreEqual('AnotherWrongPassword', DKFiscalizationSetup."Signing Certificate Password", 'The password must change after the user confirms.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ArchivedSigningCertificateIsKeptWithoutItsPrivateKey()
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        PublicCertificate: Text;
    begin
        // [SCENARIO] COM-2000: only the public part of a signing certificate is archived, so a replaced certificate's private key does not stay in the database.
        Initialize();

        // [GIVEN] An uploaded signing certificate
        CreateDKAuditSetup(POSUnit);

        // [WHEN] The certificate is archived
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();

        // [THEN] The archived certificate is the public X.509 certificate, found by its thumbprint
        DKFiscalizationSetup.Get();
        _Assert.IsTrue(DKFiscalizationSetup.IsSigningCertificateArchived(_LibraryDKFiscal.GetRSA3072TestCertThumbprint()), 'The certificate must be archived.');
        _Assert.IsTrue(DKFiscalizationSetup.GetPublicSigningCertificate(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), PublicCertificate), 'The archived certificate must be readable.');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertPublicDER(), PublicCertificate, 'Only the public certificate must be archived.');
        _Assert.IsTrue(DKArchivedSigningCert.Get(_LibraryDKFiscal.GetRSA3072TestCertThumbprint()), 'The certificate must be archived in its own record, keyed by its thumbprint.');
        _Assert.AreEqual(1, DKArchivedSigningCert.Count(), 'Only the archived certificate must be kept.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CertificateUploadedWithItsOwnPasswordIsStoredWithThatPassword()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] COM-2000 review: a certificate uploaded with its own password, as the DK wizard does with the password typed on its certificate step, is stored with that password and not opened with the password still stored in the setup.
        Initialize();

        // [GIVEN] An archived signing certificate, and a stored password that does not open the next certificate
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.Validate("Signing Certificate Password", 'StoredPassword');
        DKFiscalizationSetup.Modify();

        // [WHEN] The next certificate is uploaded with its own password
        EnqueueConfirm('2048-bit RSA key', true);
        DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [THEN] The certificate is stored together with the password that opens it
        AssertAllConfirmsRaised();
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA2048TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'The uploaded certificate must be stored.');
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), DKFiscalizationSetup."Signing Certificate Password", 'The password the certificate was uploaded with must be stored.');

        // Later tests in this codeunit sign with the original certificate.
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordThatOpensTheStoredCertificateCanBeEnteredWithoutArchiving()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-2000 review: correcting a wrong stored password keeps the certificate readable, so it is not refused and the user is not told the certificate will be lost.
        Initialize();

        // [GIVEN] A signing certificate that is not archived, stored with a password that does not open it
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] The password that opens the certificate is entered
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.Validate("Signing Certificate Password", _LibraryDKFiscal.GetTestCertPassword());
        DKFiscalizationSetup.Modify();

        // [THEN] The password is changed without any question
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), DKFiscalizationSetup."Signing Certificate Password", 'The correct password must be accepted.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler,MessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportOfASaleWithoutItsCertificateIsLoggedOnTheExportLine()
    var
        ActivityLog: Record "Activity Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] COM-2000 review: a restarted export line skips the check before the export, so a sale exported without certificateData must still leave a trace on the export line.
        Initialize();

        // [GIVEN] A sale signed with a certificate that was replaced without being archived
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-LOGCERT');
        _LibraryDKFiscal.StoreExistingRSA2048SigningCertificate();

        // [WHEN] The user continues past the warning and the SAF-T file is exported
        EnqueueConfirm('DKCT-LOGCERT was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint(), true);
        RunExport(Document, NamespaceManager);

        // [THEN] The export line logs the certificate that could not be exported
        SAFTExportLine.FindLast();
        ActivityLog.SetRange("Record ID", SAFTExportLine.RecordId());
        ActivityLog.SetRange(Status, ActivityLog.Status::Failed);
        _Assert.RecordIsNotEmpty(ActivityLog);
        AssertAllConfirmsRaised();

        // [THEN] Show Error on the completed export line shows the certificate that could not be exported
        _LastMessage := '';
        SAFTExportMgt.ShowErrorOnExportLine(SAFTExportLine);
        _Assert.IsTrue(StrPos(_LastMessage, _LibraryDKFiscal.GetRSA3072TestCertThumbprint()) > 0, StrSubstNo('Show Error must name the certificate that could not be exported, but showed ''%1''.', _LastMessage));

        // Later tests in this codeunit sign with the original certificate.
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportFailsWhenTheStoredPasswordCannotOpenTheCurrentCertificate()
    var
        ActivityLog: Record "Activity Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
    begin
        // [SCENARIO] COM-2000 review: a current certificate the stored password cannot open can be fixed by correcting the password, so the export fails as before instead of leaving out certificateData.
        Initialize();

        // [GIVEN] A sale signed with the current certificate, and a stored password that does not open it
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-BADPWD');
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] The user continues past the warning and the SAF-T file is generated
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm('DKCT-BADPWD was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint() + ' in', true);
        EnqueueConfirm(_GenerateImmediatelyQstTxt, true);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The export line fails and its error names the certificate
        AssertAllConfirmsRaised();
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.FindFirst();
        _Assert.AreEqual(SAFTExportLine.Status::Failed, SAFTExportLine.Status, 'The export line must fail when the current certificate cannot be read.');
        ActivityLog.SetRange("Record ID", SAFTExportLine.RecordId());
        ActivityLog.SetRange(Status, ActivityLog.Status::Failed);
        ActivityLog.SetFilter("Activity Message", '*' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint() + '*');
        _Assert.RecordIsNotEmpty(ActivityLog);

        // Later tests in this codeunit sign with the original certificate.
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardRefusesANewPasswordWhileTheCertificateIsNotArchived()
    var
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: the password typed on the wizard's certificate step is checked against the stored certificate, as on the setup page.
        Initialize();

        // [GIVEN] A signing certificate that is not archived
        CreateDKAuditSetup(POSUnit);

        // [WHEN] Another password is typed on the wizard's certificate step
        OpenDKWizardOnCertificateStep(Wizard);
        asserterror Wizard.DKCertUploadPage."Signing Certificate Password".SetValue('NextCertificatePassword');

        // [THEN] The password is refused until the certificate is archived
        _Assert.ExpectedError('is not archived');
    end;

    [Test]
    [HandlerFunctions('MessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardArchiveActionAllowsANewPassword()
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: the wizard's Archive Signing Certificate action archives the current certificate, after which the next certificate's password can be typed.
        Initialize();

        // [GIVEN] A signing certificate that is not archived, and the wizard open on its certificate step
        CreateDKAuditSetup(POSUnit);
        OpenDKWizardOnCertificateStep(Wizard);

        // [WHEN] The certificate is archived from the wizard and the next certificate's password is typed
        Wizard.DKCertUploadPage.ArchiveSigningCertificate.Invoke();
        Wizard.DKCertUploadPage."Signing Certificate Password".SetValue('NextCertificatePassword');

        // [THEN] The current certificate is archived
        _Assert.IsTrue(DKArchivedSigningCert.Get(_LibraryDKFiscal.GetRSA3072TestCertThumbprint()), 'The wizard must archive the current certificate.');
        Wizard.Close();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartedExportLineShowsTheCertificateWarningFirst()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        CreatedAt: DateTime;
    begin
        // [SCENARIO] COM-2000 review: restarting an export line regenerates the file, so the user must be warned about sales that will be exported without their certificate, as when the export is started.
        Initialize();

        // [GIVEN] A completed export with a sale signed with a certificate that was replaced without being archived
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-RESTART');
        _LibraryDKFiscal.StoreExistingRSA2048SigningCertificate();
        EnqueueConfirm('DKCT-RESTART was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint(), true);
        RunExport(Document, NamespaceManager);
        SAFTExportLine.FindLast();
        CreatedAt := SAFTExportLine."Created Date/Time";

        // [WHEN] The export line is restarted and the user declines the certificate warning
        EnqueueConfirm('Do you want to restart the export for this line?', true);
        EnqueueConfirm('DKCT-RESTART was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint(), false);
        SAFTExportLine.SetRecFilter();
        SAFTExportMgt.RestartTaskOnExportLine(SAFTExportLine);

        // [THEN] The warning was shown and the file is not regenerated
        AssertAllConfirmsRaised();
        SAFTExportLine.Get(SAFTExportLine.ID, SAFTExportLine."Line No.");
        _Assert.AreEqual(CreatedAt, SAFTExportLine."Created Date/Time", 'The export line must not be regenerated when the user declines the warning.');

        // Later tests in this codeunit sign with the original certificate.
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RestartWarnsAboutTheLinePeriodAfterTheHeaderDatesChanged()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        SAFTExportMgt: Codeunit "NPR DK SAF-T Cash Export Mgt.";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] COM-2000 review: a restarted line is generated for its own saved period, so the certificate warning must check that period and not dates changed on the header since.
        Initialize();

        // [GIVEN] A completed export with a sale signed with a certificate that was replaced without being archived
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-RESTPER');
        _LibraryDKFiscal.StoreExistingRSA2048SigningCertificate();
        EnqueueConfirm('DKCT-RESTPER was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint(), true);
        RunExport(Document, NamespaceManager);
        SAFTExportLine.FindLast();

        // [GIVEN] The header's dates are moved to a day without that sale
        SAFTExportHeader.Get(SAFTExportLine.ID);
        SAFTExportHeader."Starting Date" := CalcDate('<-1D>', _TestDate);
        SAFTExportHeader."Ending Date" := CalcDate('<-1D>', _TestDate);
        SAFTExportHeader.Modify();

        // [WHEN] The export line is restarted
        EnqueueConfirm('Do you want to restart the export for this line?', true);
        EnqueueConfirm('DKCT-RESTPER was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint(), false);
        SAFTExportLine.SetRecFilter();
        SAFTExportMgt.RestartTaskOnExportLine(SAFTExportLine);

        // [THEN] The warning for the sale in the line's period was shown
        AssertAllConfirmsRaised();

        // Later tests in this codeunit sign with the original certificate.
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    [Test]
    [HandlerFunctions('MessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardArchivesWithThePasswordTypedOnItsStep()
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: the wizard keeps the typed password until Finish, so its Archive action must also try that password when the stored one cannot open the certificate.
        Initialize();

        // [GIVEN] A certificate that is not archived, stored with a password that does not open it
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] The correct password is typed on the wizard's certificate step and the certificate is archived
        OpenDKWizardOnCertificateStep(Wizard);
        Wizard.DKCertUploadPage."Signing Certificate Password".SetValue(_LibraryDKFiscal.GetTestCertPassword());
        Wizard.DKCertUploadPage.ArchiveSigningCertificate.Invoke();

        // [THEN] The certificate is archived
        _Assert.IsTrue(DKArchivedSigningCert.Get(_LibraryDKFiscal.GetRSA3072TestCertThumbprint()), 'The wizard must archive the certificate with the typed password.');
        Wizard.Close();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UploadWithAPasswordThatOpensTheUnarchivedCertificateAsksToArchiveIt()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] COM-2000 review: when the password given with the upload opens the current certificate, the certificate can be archived, so the user is told to archive it instead of being offered to lose it.
        Initialize();

        // [GIVEN] A certificate that is not archived, stored with a password that does not open it
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] Another certificate is uploaded with a password that also opens the current certificate
        EnqueueConfirm('2048-bit RSA key', true);
        asserterror DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [THEN] The upload is refused until the current certificate is archived
        _Assert.ExpectedError('is not archived');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ArchivingAgainAfterThePasswordChangedKeepsTheArchivedCertificate()
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-2000: after archiving and entering the next certificate's password, archiving again must not fail on the certificate that is already archived.
        Initialize();

        // [GIVEN] An archived signing certificate, and the password of the next certificate entered
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.Validate("Signing Certificate Password", 'NextCertificatePassword');
        DKFiscalizationSetup.Modify();

        // [WHEN] The certificate is archived again
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();

        // [THEN] The archived certificate is kept once
        _Assert.AreEqual(1, DKArchivedSigningCert.Count(), 'The certificate must stay archived once.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ArchivedSigningCertificatesAreShownReadOnly()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        ArchivedSigningCerts: TestPage "NPR DK Archived Signing Certs.";
    begin
        // [SCENARIO] COM-2000: the archived certificates can be looked at but not changed, so a sale can never be exported with an edited certificate.
        Initialize();

        // [GIVEN] An archived signing certificate
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();

        // [WHEN] The archived certificates are opened for editing
        ArchivedSigningCerts.OpenEdit();

        // [THEN] The certificate is listed and the page cannot change it
        _Assert.IsTrue(ArchivedSigningCerts.First(), 'The archived certificate must be listed.');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), ArchivedSigningCerts.Thumbprint.Value(), 'The archived certificate must be listed by its thumbprint.');
        _Assert.IsFalse(ArchivedSigningCerts.Editable(), 'The archived certificates must be read-only.');
        _Assert.IsFalse(ArchivedSigningCerts.Thumbprint.Editable(), 'The thumbprint of an archived certificate must not be editable.');
        ArchivedSigningCerts.Close();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CurrentCertificateThatCannotBeReadIsReportedBeforeTheExport()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
    begin
        // [SCENARIO] COM-2000 review: the check must agree with the export. A current certificate the export cannot read leaves certificateData out, so the check must warn.
        Initialize();

        // [GIVEN] A sale signed with the current certificate, which is not archived and can no longer be read from the setup
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-UNREADCERT');
        DKFiscalizationSetup.Get();
        Clear(DKFiscalizationSetup."Signing Certificate");
        DKFiscalizationSetup.Modify();

        // [WHEN] The export is started and the user declines
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm('DKCT-UNREADCERT was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint() + ', but', false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned that the certificate cannot be exported
        AssertAllConfirmsRaised();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BackgroundExportSchedulesOneDanishGeneratorTask()
    var
        ScheduledTask: Record "Scheduled Task";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        // [SCENARIO] A background export schedules one task running the Danish generator, not the Norwegian one.
        Initialize();

        // [GIVEN] An export set to run in the background in the future, so no confirmation is asked
        CreateExportHeader(SAFTExportHeader, DMY2Date(1, 1, Date2DMY(WorkDate(), 3)), DMY2Date(31, 12, Date2DMY(WorkDate(), 3)), true);
        SAFTExportHeader."Earliest Start Date/Time" := CreateDateTime(Today() + 30, 0T);
        SAFTExportHeader.Modify();

        // [WHEN] The export is started
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] One line is scheduled with the Danish generator codeunit
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        _Assert.AreEqual(1, SAFTExportLine.Count(), 'A background export must create one line.');
        SAFTExportLine.FindFirst();
        _Assert.IsTrue(ScheduledTask.Get(SAFTExportLine."Task ID"), 'A task must be scheduled for the export line.');
        _Assert.AreEqual(Codeunit::"NPR DK Gen. SAF-T Cash File", ScheduledTask."Run Codeunit", 'The task must run the Danish SAF-T generator.');
        _Assert.AreEqual(Codeunit::"NPR DK SAF-T Exp. Err. Handler", ScheduledTask."Failure Codeunit", 'The task must use the Danish error handler.');

        // [CLEANUP]
        TaskScheduler.CancelTask(SAFTExportLine."Task ID");
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FileNameMarksTheOnlyFile()
    var
        SAFTXMLHelper: Codeunit "NPR DK SAF-T XML Helper";
    begin
        // [SCENARIO] SKAT file naming: the file number must be 1_1 because output is always a single file.
        _Assert.AreEqual(
            'SAF-T Cash Register_12345678_20260515234556_1_1.xml',
            SAFTXMLHelper.GetFilePath('12345678', CreateDateTime(DMY2Date(15, 5, 2026), 234556T), 1, 1),
            'The file name must follow the SKAT naming standard for a single file.');
        _Assert.AreEqual(
            'SAF-T Cash Register_12345678_20260515090507_1_1.xml',
            SAFTXMLHelper.GetFilePath('12345678', CreateDateTime(DMY2Date(15, 5, 2026), 090507T), 1, 1),
            'The hour in the file name must be zero-padded to two digits.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashSaleCarriesTransactionTypeEmployeeAndFlags()
    var
        POSEntry: Record "NPR POS Entry";
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        TransactionXPath: Text;
        TransType: Text;
    begin
        // [SCENARIO] SKAT technical description v2.0 section 6.1: transType, empID, voidTransaction and trainingID are mandatory.
        // transType must be declared in basics with basicType 11 and a predefined transaction code (code list v1.3.0 section 2.3).
        Initialize();

        // [GIVEN] A cash sale made by a salesperson
        _LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        CreateFiscalSale(POSEntry, 'DKCT-CASH', Salesperson.Code, 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type is declared in basics as a cash sale (11001)
        TransactionXPath := TransactionXPathFor(POSEntry);
        TransType := SelectText(Document, NamespaceManager, TransactionXPath + '/s:transType');
        AssertBasic(Document, NamespaceManager, TransType, '11', '11001');

        // [THEN] The employee is the salesperson, and the sale is neither cancelled nor a training sale
        _Assert.AreEqual(Salesperson.Code, SelectText(Document, NamespaceManager, TransactionXPath + '/s:empID'), 'empID must be the salesperson of the sale.');
        _Assert.AreEqual('false', SelectText(Document, NamespaceManager, TransactionXPath + '/s:voidTransaction'), 'A completed sale is not cancelled.');
        _Assert.AreEqual('false', SelectText(Document, NamespaceManager, TransactionXPath + '/s:trainingID'), 'The POS has no training mode, so no sale is a training sale.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReturnSaleIsReportedAsReturnPayment()
    var
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A sale that only returns goods and pays the customer back is transaction code 11006 (Return payment).
        Initialize();

        // [GIVEN] A sale with only a returned item
        CreateFiscalSale(POSEntry, 'DKCT-RET', '', -125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), -1, -125, -100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to Return payment
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11006');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithSoldAndReturnedItemsIsReportedAsCashSaleAndReturn()
    var
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A sale that both sells and returns goods is transaction code 11016 (Cash sale and return).
        Initialize();

        // [GIVEN] A sale with one sold and one returned item
        CreateFiscalSale(POSEntry, 'DKCT-MIX', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 2, 250, 200);
        AddItemLine(POSEntry, 20000, CreateItemNo(), -1, -125, -100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to Cash sale and return
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11016');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleIsReportedAsCreditSale()
    var
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] A POS sale to a customer account is transaction code 11002 (Credit sale).
        Initialize();

        // [GIVEN] A credit sale
        CreateFiscalSale(POSEntry, 'DKCT-CRED', '', 125);
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Credit Sale";
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to Credit sale
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11002');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesLinesAreExportedAsTransactionLines()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        LineXPath: Text;
        ItemNo: Code[20];
    begin
        // [SCENARIO] SKAT technical description v2.0 section 6.2: each receipt line is a ctLine with article, quantity, amounts and VAT.
        Initialize();

        // [GIVEN] A sale with an item line and a comment line
        ItemNo := CreateItemNo();
        CreateFiscalSale(POSEntry, 'DKCT-LINES', '', 250);
        AddItemLine(POSEntry, 10000, ItemNo, 2, 250, 200);
        AddSalesLine(POSEntry, 20000, SalesLine.Type::Comment, '', 0, 0, 0, 'Thank you');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Only the item line is a ctLine, since the comment carries no amount
        LineXPath := TransactionXPathFor(POSEntry) + '/s:ctLine';
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, LineXPath), 'Only lines with an article must be exported as ctLine.');

        // [THEN] The line references the transaction and holds the article, quantity and amounts
        _Assert.AreEqual(Format(POSEntry."Entry No."), SelectText(Document, NamespaceManager, LineXPath + '/s:nr'), 'ctLine nr must reference the cashtransaction nr.');
        _Assert.AreEqual('10000', SelectText(Document, NamespaceManager, LineXPath + '/s:lineID'), 'lineID must be the line number.');
        _Assert.AreEqual(ItemNo, SelectText(Document, NamespaceManager, LineXPath + '/s:artID'), 'artID must be the item number.');
        _Assert.AreEqual('2', SelectText(Document, NamespaceManager, LineXPath + '/s:qnt'), 'qnt must be the line quantity.');
        _Assert.AreEqual('250', SelectText(Document, NamespaceManager, LineXPath + '/s:lineAmntIn'), 'lineAmntIn must be the amount including VAT.');
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, LineXPath + '/s:lineAmntEx'), 'lineAmntEx must be the amount excluding VAT.');
        _Assert.AreEqual('C', SelectText(Document, NamespaceManager, LineXPath + '/s:amntTp'), 'A sold line increases revenue and must be C.');
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, LineXPath + '/s:lineType'), '05', '');

        // [THEN] The line VAT is reported
        _Assert.AreEqual('25', SelectText(Document, NamespaceManager, LineXPath + '/s:vat/s:vatPerc'), 'vatPerc must be the line VAT %.');
        _Assert.AreEqual('50', SelectText(Document, NamespaceManager, LineXPath + '/s:vat/s:vatAmnt'), 'vatAmnt must be the line VAT amount.');
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, LineXPath + '/s:vat/s:vatBasAmnt'), 'vatBasAmnt must be the line amount excluding VAT.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReturnedLineIsDebit()
    var
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        LineXPath: Text;
    begin
        // [SCENARIO] A returned line decreases revenue, so it is amntTp D with positive amounts and quantity (the sign is carried by amntTp).
        Initialize();

        // [GIVEN] A sale with a returned item
        CreateFiscalSale(POSEntry, 'DKCT-RETLN', '', -125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), -1, -125, -100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The line is a debit with absolute amounts
        LineXPath := TransactionXPathFor(POSEntry) + '/s:ctLine';
        _Assert.AreEqual('D', SelectText(Document, NamespaceManager, LineXPath + '/s:amntTp'), 'A returned line must be D.');
        _Assert.AreEqual('125', SelectText(Document, NamespaceManager, LineXPath + '/s:lineAmntIn'), 'The amount sign is carried by amntTp.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, LineXPath + '/s:qnt'), 'The quantity sign is carried by amntTp.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NonItemLineReferencesAnExportedArticle()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ArticleXPath: Text;
        ArtID: Text;
    begin
        // [SCENARIO] SKAT's validation script (v1.0.9) requires artID on every sale line, and every artID must exist in articles.
        Initialize();

        // [GIVEN] A sale of a gift voucher, which is not an item
        CreateFiscalSale(POSEntry, 'DKCT-VOUCH', '', 100);
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Voucher, 'DKGIFTVOUCHER', 1, 100, 100, 'Gift voucher');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The line references the voucher number, and that reference is an article
        ArtID := SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:ctLine/s:artID');
        _Assert.IsTrue(ArtID.Contains('DKGIFTVOUCHER'), 'artID must identify the voucher number.');
        ArticleXPath := StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']', ArtID);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, ArticleXPath), 'Every artID used in a ctLine must be exported as exactly one article.');
        _Assert.AreEqual('Gift voucher', SelectText(Document, NamespaceManager, ArticleXPath + '/s:artDesc'), 'The article description must be the line description.');
        _Assert.AreEqual(
            Format(POSEntry."Entry Date", 0, 9), SelectText(Document, NamespaceManager, ArticleXPath + '/s:dateOfEntry'),
            'dateOfEntry is mandatory in the XSD and must be the date the article was first sold.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NonItemLineNumberDoesNotCollideWithAnItemNumber()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ItemNo: Code[20];
        ArtID: Text;
    begin
        // [SCENARIO] PR review: G/L, customer and voucher numbers share the artID space with item numbers, so equal numbers must not produce two articles with the same artID.
        Initialize();

        // [GIVEN] An item, and a sale of a G/L account line whose number equals that item number
        ItemNo := CreateItemNo();
        CreateFiscalSale(POSEntry, 'DKCT-COLL', '', 100);
        AddSalesLine(POSEntry, 10000, SalesLine.Type::"G/L Account", ItemNo, 1, 100, 100, 'Service fee');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The item keeps its own single article, and the G/L line references a different one
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']', ItemNo)),
            'An artID must identify exactly one article.');
        ArtID := SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:ctLine/s:artID');
        _Assert.AreNotEqual(ItemNo, ArtID, 'A G/L line must not reference the article of an item with the same number.');
        _Assert.AreEqual(
            'Service fee', SelectText(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']/s:artDesc', ArtID)),
            'The G/L line must reference its own article.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ArticleDateIsTheEarliestSaleInThePeriod()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        EarlierPOSEntry: Record "NPR POS Entry";
        LaterPOSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ArtID: Text;
    begin
        // [SCENARIO] PR review: entries are exported per store and POS unit, so the first entry the export reaches is not always the earliest sale.
        Initialize();

        // [GIVEN] The same voucher sold today and, in an entry created afterwards, yesterday
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKCT-DATE2', 100);
        FindFiscalEntry(LaterPOSEntry, 'DKCT-DATE2');
        AddSalesLine(LaterPOSEntry, 10000, SalesLine.Type::Voucher, 'DKVOUCHERDATE', 1, 100, 100, 'Gift voucher');
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate - 1, 'DKCT-DATE1', 100);
        FindFiscalEntry(EarlierPOSEntry, 'DKCT-DATE1');
        AddSalesLine(EarlierPOSEntry, 10000, SalesLine.Type::Voucher, 'DKVOUCHERDATE', 1, 100, 100, 'Gift voucher');

        // [WHEN] The SAF-T file is exported for both days
        RunExportForPeriod(_TestDate - 1, _TestDate, Document, NamespaceManager);

        // [THEN] The article's dateOfEntry is the earlier sale
        ArtID := SelectText(Document, NamespaceManager, TransactionXPathFor(EarlierPOSEntry) + '/s:ctLine/s:artID');
        _Assert.AreEqual(
            Format(_TestDate - 1, 0, 9),
            SelectText(Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:articles/s:article[s:artID=''%1'']/s:dateOfEntry', ArtID)),
            'dateOfEntry must be the earliest sale of the article in the period.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EFTPaymentFallsBackToTheAuthorisationNumber()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        EFTPaymentMethod: Record "NPR POS Payment Method";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: the External Terminal integration only stores the authorisation number, which is the terminal reference printed on the receipt.
        Initialize();

        // [GIVEN] A card payment whose EFT transaction only has an authorisation number
        CreatePaymentMethod(EFTPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        CreateFiscalSale(POSEntry, 'DKCT-AUTH', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        AddPaymentLine(POSEntry, 10000, EFTPaymentMethod.Code, 125);
        CreateEFTTransaction(EFTTransactionRequest, POSEntry, 10000);
        EFTTransactionRequest."Authorisation Number" := 'AUTH-123456';
        EFTTransactionRequest.Modify();

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The authorisation number is the payment reference
        _Assert.AreEqual(
            'AUTH-123456', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:payment/s:paymentRefID'),
            'paymentRefID must fall back to the authorisation number.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PaymentMappedToMobilePayCarriesItsReference()
    var
        DKPOSPaymMethMapping: Record "NPR DK POS Paym. Meth. Mapping";
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        MobilePayPaymentMethod: Record "NPR POS Payment Method";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: whether paymentRefID is required follows the SKAT code (12002, 12003, 12011), not the POS processing type.
        Initialize();

        // [GIVEN] A non-EFT payment method mapped to MobilePay, with a terminal transaction for the payment
        CreatePaymentMethod(MobilePayPaymentMethod, Enum::"NPR Payment Processing Type"::CHECK);
        DKPOSPaymMethMapping."POS Payment Method Code" := MobilePayPaymentMethod.Code;
        DKPOSPaymMethMapping."SAF-T Payment Type" := DKPOSPaymMethMapping."SAF-T Payment Type"::"Mobile Phone App";
        DKPOSPaymMethMapping.Insert();
        CreateFiscalSale(POSEntry, 'DKCT-MOBILE', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        AddPaymentLine(POSEntry, 10000, MobilePayPaymentMethod.Code, 125);
        CreateEFTTransaction(EFTTransactionRequest, POSEntry, 10000);
        EFTTransactionRequest."External Transaction ID" := 'MOBILEPAY-777';
        EFTTransactionRequest.Modify();

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The MobilePay payment carries its reference
        _Assert.AreEqual(
            'MOBILEPAY-777', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:payment/s:paymentRefID'),
            'A payment reported as 12011 must carry paymentRefID.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashRoundingDoesNotTurnACashSaleIntoAReturn()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: POS Create Entry inserts rounding lines with reversed sign, so rounding a sale down adds a negative line. That is not a returned item.
        Initialize();

        // [GIVEN] A sale of an item at 100.25 paid with 100.00 in cash, with a -0.25 rounding line
        CreateFiscalSale(POSEntry, 'DKCT-ROUND', '', 100);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 100.25, 80.2);
        AddSalesLine(POSEntry, 20000, SalesLine.Type::Rounding, '', -1, -0.25, -0.25, 'Rounding');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction is still a cash sale
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11001');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashRoundingDoesNotTurnAReturnIntoASale()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: a pure return with a positive rounding line must stay a Return payment (11006).
        Initialize();

        // [GIVEN] A return of an item at 100.25 refunded with 100.50 in cash, with a +0.25 rounding line
        CreateFiscalSale(POSEntry, 'DKCT-RETRND', '', -100.5);
        AddItemLine(POSEntry, 10000, CreateItemNo(), -1, -100.25, -80.2);
        AddSalesLine(POSEntry, 20000, SalesLine.Type::Rounding, '', 1, 0.25, 0.25, 'Rounding');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction is still a return payment
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11006');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleSignedOutsideTheExportPeriodKeepsItsSignature()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: the audit log timestamp is the signing time, which can fall outside the export period (sales around midnight, time zones).
        // The signature of every exported transaction must still be found.
        Initialize();

        // [GIVEN] A sale dated on an earlier day whose audit log entry was signed now
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-SIGNDAY');

        // [WHEN] The SAF-T file is exported for the sale's date
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction carries its signature and certificate
        _Assert.AreNotEqual('', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:signature'), 'The signature must be exported.');
        _Assert.AreNotEqual('', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:certificateData'), 'The certificate must be exported.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SpecialCharactersAreEscapedOnlyOnce()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: text was XML-escaped by the helper and again by the XML writer, so SKAT read 'Salt &amp;amp; Pepper'.
        Initialize();

        // [GIVEN] A sale of an item whose line description contains '&' and '<'
        CreateFiscalSale(POSEntry, 'DKCT-ESC', '', 125);
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Item, CreateItemNo(), 1, 125, 100, 'Salt & Pepper <XL>');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The description reads back exactly as entered
        _Assert.AreEqual(
            'Salt & Pepper <XL>', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:ctLine/s:cashTransLineDescr'),
            'Text must be escaped exactly once.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeletingAPaymentMethodDeletesItsDKMapping()
    var
        DKPOSPaymMethMapping: Record "NPR DK POS Paym. Meth. Mapping";
        POSPaymentMethod: Record "NPR POS Payment Method";
    begin
        // [SCENARIO] BCQuality review: a mapping left behind by a deleted payment method would be applied to a new method that reuses the code.
        Initialize();

        // [GIVEN] An EFT payment method mapped to Dankort
        CreatePaymentMethod(POSPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        DKPOSPaymMethMapping."POS Payment Method Code" := POSPaymentMethod.Code;
        DKPOSPaymMethMapping."SAF-T Payment Type" := DKPOSPaymMethMapping."SAF-T Payment Type"::"Debit Card";
        DKPOSPaymMethMapping.Insert();

        // [WHEN] The payment method is deleted
        POSPaymentMethod.Delete(true);

        // [THEN] Its mapping is deleted too
        _Assert.IsFalse(DKPOSPaymMethMapping.Get(POSPaymentMethod.Code), 'The DK mapping of a deleted payment method must be deleted.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PaymentLinesAreReportedWithTheMappedMeansOfPayment()
    var
        DKPOSPaymMethMapping: Record "NPR DK POS Paym. Meth. Mapping";
        CashPaymentMethod: Record "NPR POS Payment Method";
        DankortPaymentMethod: Record "NPR POS Payment Method";
        POSEntry: Record "NPR POS Entry";
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        PaymentXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v2.0 section 6.8: each means of payment is a payment element, declared in basics with basicType 12.
        Initialize();

        // [GIVEN] A cash payment method and an EFT payment method mapped to Dankort
        CreatePaymentMethod(CashPaymentMethod, Enum::"NPR Payment Processing Type"::CASH);
        CreatePaymentMethod(DankortPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        DKPOSPaymMethMapping."POS Payment Method Code" := DankortPaymentMethod.Code;
        DKPOSPaymMethMapping."SAF-T Payment Type" := DKPOSPaymMethMapping."SAF-T Payment Type"::"Debit Card";
        DKPOSPaymMethMapping.Insert();

        // [GIVEN] A sale paid partly in cash and partly by Dankort
        _LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        CreateFiscalSale(POSEntry, 'DKCT-PAY', Salesperson.Code, 250);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 2, 250, 200);
        AddPaymentLine(POSEntry, 10000, CashPaymentMethod.Code, 50);
        AddPaymentLine(POSEntry, 20000, DankortPaymentMethod.Code, 200);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Both payments are reported with amount and employee
        _Assert.AreEqual(2, CountNodes(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:payment'), 'Each payment line must be a payment element.');
        PaymentXPath := StrSubstNo('%1/s:payment[s:paymentType=''%2'']', TransactionXPathFor(POSEntry), DankortPaymentMethod.Code);
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, PaymentXPath + '/s:paidAmnt'), 'paidAmnt must be the paid amount.');
        _Assert.AreEqual(Salesperson.Code, SelectText(Document, NamespaceManager, PaymentXPath + '/s:empID'), 'The payment empID must be the salesperson.');

        // [THEN] The mapped method is Dankort (12002), and the unmapped cash method falls back to Cash (12001)
        AssertBasic(Document, NamespaceManager, DankortPaymentMethod.Code, '12', '12002');
        AssertBasic(Document, NamespaceManager, CashPaymentMethod.Code, '12', '12001');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnmappedEFTPaymentMethodIsReportedAsCreditCard()
    var
        EFTPaymentMethod: Record "NPR POS Payment Method";
        VoucherPaymentMethod: Record "NPR POS Payment Method";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] Without a DK mapping, the means of payment is derived from the processing type.
        Initialize();

        // [GIVEN] An unmapped EFT and an unmapped voucher payment method
        CreatePaymentMethod(EFTPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        CreatePaymentMethod(VoucherPaymentMethod, Enum::"NPR Payment Processing Type"::VOUCHER);

        // [GIVEN] A sale paid with both
        CreateFiscalSale(POSEntry, 'DKCT-NOMAP', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        AddPaymentLine(POSEntry, 10000, EFTPaymentMethod.Code, 100);
        AddPaymentLine(POSEntry, 20000, VoucherPaymentMethod.Code, 25);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] EFT falls back to Credit card (12003) and voucher to Gift token (12005)
        AssertBasic(Document, NamespaceManager, EFTPaymentMethod.Code, '12', '12003');
        AssertBasic(Document, NamespaceManager, VoucherPaymentMethod.Code, '12', '12005');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EFTPaymentCarriesTheTerminalTransactionID()
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
        EFTPaymentMethod: Record "NPR POS Payment Method";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] Code list changelog v1.5.0: paymentRefID is mandatory for integrated card and mobile payments (12002, 12003, 12011).
        Initialize();

        // [GIVEN] A sale paid by an integrated card terminal
        CreatePaymentMethod(EFTPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        CreateFiscalSale(POSEntry, 'DKCT-EFT', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        AddPaymentLine(POSEntry, 10000, EFTPaymentMethod.Code, 125);
        EFTTransactionRequest.Init();
        EFTTransactionRequest."Sales Ticket No." := POSEntry."Document No.";
        EFTTransactionRequest."Register No." := POSEntry."POS Unit No.";
        EFTTransactionRequest."Sales Line No." := 10000;
        EFTTransactionRequest.Successful := true;
        EFTTransactionRequest."External Transaction ID" := 'DKTERMINAL-4711';
        EFTTransactionRequest.Insert(true);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The payment carries the terminal's transaction ID
        _Assert.AreEqual(
            'DKTERMINAL-4711', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:payment/s:paymentRefID'),
            'paymentRefID must be the transaction ID from the payment terminal.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SignedTransactionCarriesThePublicSigningCertificate()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        CertificateData: Text;
        CR: Char;
        LF: Char;
    begin
        // [SCENARIO] Digital-signature guide v1.5.2 section 1.5.2: certificateData holds the OCES3 certificate without private key, as PEM X.509.
        Initialize();

        // [GIVEN] DK fiscalization with a signing certificate and a signed sale
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-SIGN');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] certificateData is the public certificate in PEM format
        CertificateData := SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:certificateData');
        _Assert.IsTrue(CertificateData.StartsWith('-----BEGIN CERTIFICATE-----'), 'certificateData must start with the PEM header.');
        CR := 13;
        LF := 10;
        CertificateData := DelChr(CertificateData, '=', Format(CR) + Format(LF));
        _Assert.AreEqual(
            '-----BEGIN CERTIFICATE-----' + _LibraryDKFiscal.GetRSA3072TestCertPublicDER() + '-----END CERTIFICATE-----', CertificateData,
            'certificateData must be the public part of the signing certificate.');
        _Assert.AreNotEqual('', SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:signature'), 'The signed sale must carry its signature.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SignedCreditSaleIsExportedWithItsSignature()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        Signature: Text;
    begin
        // [SCENARIO] COM-1863: a credit sale is a cashtransaction, so it is signed when it ends and the export must carry that signature without warning about it.
        Initialize();

        // [GIVEN] DK fiscalization with a signing certificate and a credit sale whose end was logged on the DK POS unit
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-CREDSIGN', POSAuditLog."Action Type"::CREDIT_SALE_END);

        // [WHEN] The SAF-T file is exported, and no unsigned-transaction warning is expected before it
        RunExport(Document, NamespaceManager);

        // [THEN] The credit sale carries the signature of its sale end and the signing certificate
        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::CREDIT_SALE_END);
        POSAuditLog.SetAutoCalcFields("Electronic Signature");
        POSAuditLog.FindFirst();
        _Assert.IsTrue(POSAuditLog."Electronic Signature".HasValue(), 'The credit sale end must be signed.');
        Signature := SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:signature');
        _Assert.AreEqual(ReadSignature(POSAuditLog), Signature, 'The credit sale must carry the signature of its sale end.');
        _Assert.IsTrue(
            SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:certificateData').StartsWith('-----BEGIN CERTIFICATE-----'),
            'The signed credit sale must carry the signing certificate.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashTransactionElementsFollowTheSchemaSequence()
    var
        CashPaymentMethod: Record "NPR POS Payment Method";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        Salesperson: Record "Salesperson/Purchaser";
        VATPostingSetup: Record "VAT Posting Setup";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        TransactionXPath: Text;
    begin
        // [SCENARIO] SKAT XSD v1.0.4 declares the cashtransaction, ctLine, vat and payment children as xsd:sequence, so their order is part of validity.
        Initialize();

        // [GIVEN] A signed cash sale with an item line and a cash payment
        CreateDKAuditSetup(POSUnit);
        _LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        CreatePaymentMethod(CashPaymentMethod, Enum::"NPR Payment Processing Type"::CASH);
        CreateVATPostingSetup(VATPostingSetup, 25);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-ORDER');
        POSEntry."Salesperson Code" := Salesperson.Code;
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(POSEntry, 10000, VATPostingSetup);
        AddPaymentLine(POSEntry, 10000, CashPaymentMethod.Code, 125);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Every element appears in the order of the XSD sequence
        TransactionXPath := TransactionXPathFor(POSEntry);
        _Assert.AreEqual(
            'nr,transID,transType,transAmntIn,transAmntEx,amntTp,empID,transDate,transTime,ctLine,payment,signature,keyVersion,certificateData,voidTransaction,trainingID',
            ChildNames(Document, NamespaceManager, TransactionXPath), 'The cashtransaction children must follow the XSD sequence.');
        _Assert.AreEqual(
            'nr,lineID,lineType,artID,qnt,lineAmntIn,lineAmntEx,amntTp,cashTransLineDescr,vat',
            ChildNames(Document, NamespaceManager, TransactionXPath + '/s:ctLine'), 'The ctLine children must follow the XSD sequence.');
        _Assert.AreEqual(
            'vatCode,vatPerc,vatAmnt,vatAmntTp,vatBasAmnt',
            ChildNames(Document, NamespaceManager, TransactionXPath + '/s:ctLine/s:vat'), 'The ctLine vat children must follow the XSD sequence.');
        _Assert.AreEqual(
            'paymentType,paidAmnt,empID',
            ChildNames(Document, NamespaceManager, TransactionXPath + '/s:payment'), 'The payment children must follow the XSD sequence.');
        _Assert.AreEqual(
            'vatCode,dateOfEntry,vatDesc,standardVatCode',
            ChildNames(Document, NamespaceManager, VatCodeDetailXPath(VATPostingSetup."VAT Identifier")), 'The vatCodeDetail children must follow the XSD sequence.');
        _Assert.AreEqual(
            'periodNumber,periodDesc,startDatePeriod,startTimePeriod,endDatePeriod,endTimePeriod',
            ChildNames(Document, NamespaceManager, '/s:auditfile/s:company/s:periods/s:period'), 'The period children must follow the XSD sequence.');

        // [THEN] vatCodeDetails and periods come between generalLedger and employees in company
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:generalLedger/following-sibling::*[1][self::s:vatCodeDetails]'),
            'vatCodeDetails must directly follow generalLedger in company.');
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:vatCodeDetails/following-sibling::*[1][self::s:periods]'),
            'periods must directly follow vatCodeDetails in company.');
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:periods/following-sibling::*[1][self::s:employees]'),
            'employees must directly follow periods in company.');

        // [THEN] basics comes between articles and location in company
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:articles/following-sibling::*[1][self::s:basics]'),
            'basics must directly follow articles in company.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EachCodeIsDeclaredOnceInBasics()
    var
        CashPaymentMethod: Record "NPR POS Payment Method";
        FirstPOSEntry: Record "NPR POS Entry";
        SecondPOSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        BasicIDs: List of [Text];
        Nodes: XmlNodeList;
        Node: XmlNode;
        BasicID: Text;
    begin
        // [SCENARIO] SKAT's validation script rejects duplicate basicIDs across all basicTypes.
        Initialize();

        // [GIVEN] Two cash sales of the same kind, paid in cash
        CreatePaymentMethod(CashPaymentMethod, Enum::"NPR Payment Processing Type"::CASH);
        CreateFiscalSale(FirstPOSEntry, 'DKCT-DUP1', '', 125);
        AddItemLine(FirstPOSEntry, 10000, CreateItemNo(), 1, 125, 100);
        AddPaymentLine(FirstPOSEntry, 10000, CashPaymentMethod.Code, 125);
        CreateFiscalSale(SecondPOSEntry, 'DKCT-DUP2', '', 125);
        AddItemLine(SecondPOSEntry, 10000, CreateItemNo(), 1, 125, 100);
        AddPaymentLine(SecondPOSEntry, 10000, CashPaymentMethod.Code, 125);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] No basicID is declared twice
        Document.SelectNodes('/s:auditfile/s:company/s:basics/s:basic/s:basicID', NamespaceManager, Nodes);
        _Assert.AreNotEqual(0, Nodes.Count(), 'basics must be exported.');
        foreach Node in Nodes do begin
            BasicID := Node.AsXmlElement().InnerText();
            _Assert.IsFalse(BasicIDs.Contains(BasicID), StrSubstNo('basicID ''%1'' is declared more than once.', BasicID));
            BasicIDs.Add(BasicID);
        end;

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VATCodeOfEachLineIsDeclaredInVatCodeDetails()
    var
        POSEntry: Record "NPR POS Entry";
        StandardVATPostingSetup: Record "VAT Posting Setup";
        ZeroVATPostingSetup: Record "VAT Posting Setup";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        StandardDetailXPath: Text;
        ZeroDetailXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.3 sections 3.10-3.11: vatCodeDetails is mandatory and maps every vatCode used on a line to a standard VAT code.
        Initialize();

        // [GIVEN] A sale with a 25 % line and a 0 % line, each posted with its own VAT posting setup
        CreateVATPostingSetup(StandardVATPostingSetup, 25);
        CreateVATPostingSetup(ZeroVATPostingSetup, 0);
        CreateFiscalSale(POSEntry, 'DKVAT-CODES', '', 175);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(POSEntry, 10000, StandardVATPostingSetup);
        AddItemLine(POSEntry, 20000, CreateItemNo(), 1, 50, 50);
        SetLineVAT(POSEntry, 20000, ZeroVATPostingSetup);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Each ctLine carries the VAT identifier of its line as vatCode
        _Assert.AreEqual(
            StandardVATPostingSetup."VAT Identifier", SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:ctLine[s:lineID=''10000'']/s:vat/s:vatCode'),
            'The 25 % line must carry its VAT identifier as vatCode.');
        _Assert.AreEqual(
            ZeroVATPostingSetup."VAT Identifier", SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:ctLine[s:lineID=''20000'']/s:vat/s:vatCode'),
            'The 0 % line must carry its VAT identifier as vatCode.');

        // [THEN] Each vatCode is declared in vatCodeDetails with its first use, the setup description and SKAT's standard code (1 = 25 %, 0 = 0 %)
        StandardDetailXPath := VatCodeDetailXPath(StandardVATPostingSetup."VAT Identifier");
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, StandardDetailXPath), 'The 25 % vatCode must be declared once in vatCodeDetails.');
        _Assert.AreEqual(Format(_TestDate, 0, 9), SelectText(Document, NamespaceManager, StandardDetailXPath + '/s:dateOfEntry'), 'dateOfEntry must be the date the code was first used.');
        _Assert.AreEqual(StandardVATPostingSetup.Description, SelectText(Document, NamespaceManager, StandardDetailXPath + '/s:vatDesc'), 'vatDesc must be the VAT posting setup description.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, StandardDetailXPath + '/s:standardVatCode'), 'A 25 % code must map to standard VAT code 1.');

        ZeroDetailXPath := VatCodeDetailXPath(ZeroVATPostingSetup."VAT Identifier");
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, ZeroDetailXPath), 'The 0 % vatCode must be declared once in vatCodeDetails.');
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, ZeroDetailXPath + '/s:standardVatCode'), 'A 0 % code must map to standard VAT code 0.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VATCodeUsedOnSeveralDaysIsDeclaredOnceWithItsFirstUse()
    var
        EarlierPOSEntry: Record "NPR POS Entry";
        LaterPOSEntry: Record "NPR POS Entry";
        VATPostingSetup: Record "VAT Posting Setup";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        DetailXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.3 section 3.11: dateOfEntry is the first use of the code, and a code is declared once.
        Initialize();

        // [GIVEN] The same VAT code used on a sale today and, on another POS unit, on a sale yesterday
        CreateVATPostingSetup(VATPostingSetup, 25);
        CreateFiscalSale(LaterPOSEntry, 'DKVAT-LATER', '', 125);
        AddItemLine(LaterPOSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(LaterPOSEntry, 10000, VATPostingSetup);
        CreateFiscalSale(EarlierPOSEntry, 'DKVAT-EARLIER', '', 125);
        EarlierPOSEntry."Entry Date" := _TestDate - 1;
        EarlierPOSEntry.Modify();
        AddItemLine(EarlierPOSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(EarlierPOSEntry, 10000, VATPostingSetup);

        // [WHEN] Both days are exported
        RunExportForPeriod(_TestDate - 1, _TestDate, Document, NamespaceManager);

        // [THEN] The code is declared once, dated on its first use
        DetailXPath := VatCodeDetailXPath(VATPostingSetup."VAT Identifier");
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, DetailXPath), 'A vatCode used on several lines must be declared once.');
        _Assert.AreEqual(Format(_TestDate - 1, 0, 9), SelectText(Document, NamespaceManager, DetailXPath + '/s:dateOfEntry'), 'dateOfEntry must be the earliest use in the export.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VATCodeWithoutSetupDescriptionIsDescribedByItsCode()
    var
        POSEntry: Record "NPR POS Entry";
        VATPostingSetup: Record "VAT Posting Setup";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: vatDesc is mandatory in vatCodeDetail, but the VAT posting setup description is optional and often blank.
        // A blank description dropped vatDesc from the file.
        Initialize();

        // [GIVEN] A sale whose line uses a VAT posting setup without a description
        CreateVATPostingSetup(VATPostingSetup, 25);
        VATPostingSetup.Description := '';
        VATPostingSetup.Modify();
        CreateFiscalSale(POSEntry, 'DKVAT-NODESC', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(POSEntry, 10000, VATPostingSetup);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The vatCode is described by the code itself
        _Assert.AreEqual(
            VATPostingSetup."VAT Identifier", SelectText(Document, NamespaceManager, VatCodeDetailXPath(VATPostingSetup."VAT Identifier") + '/s:vatDesc'),
            'vatDesc must fall back to the vatCode when the VAT posting setup has no description.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExportPeriodIsReportedAsCalendarMonthPeriods()
    var
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        StartingDate: Date;
        EndingDate: Date;
        PeriodXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.3 sections 3.12-3.13: periods is mandatory and lists the periods the audit file covers.
        Initialize();

        // [GIVEN] An export from the middle of January to the middle of February
        StartingDate := DMY2Date(15, 1, Date2DMY(WorkDate(), 3) - 30);
        EndingDate := DMY2Date(10, 2, Date2DMY(WorkDate(), 3) - 30);

        // [WHEN] The SAF-T file is exported
        RunExportForPeriod(StartingDate, EndingDate, Document, NamespaceManager);

        // [THEN] There is one period per calendar month, cut to the export dates and covering whole days
        PeriodXPath := '/s:auditfile/s:company/s:periods/s:period';
        _Assert.AreEqual(2, CountNodes(Document, NamespaceManager, PeriodXPath), 'Each calendar month in the export must be one period.');

        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, PeriodXPath + '[1]/s:periodNumber'), 'The first period must be number 1.');
        _Assert.AreNotEqual('', SelectText(Document, NamespaceManager, PeriodXPath + '[1]/s:periodDesc'), 'A period must have a description.');
        _Assert.AreEqual(Format(StartingDate, 0, 9), SelectText(Document, NamespaceManager, PeriodXPath + '[1]/s:startDatePeriod'), 'The first period must start on the export starting date.');
        _Assert.AreEqual('00:00:00', SelectText(Document, NamespaceManager, PeriodXPath + '[1]/s:startTimePeriod'), 'A period must start at the beginning of the day.');
        _Assert.AreEqual(Format(CalcDate('<CM>', StartingDate), 0, 9), SelectText(Document, NamespaceManager, PeriodXPath + '[1]/s:endDatePeriod'), 'The first period must end on the last day of January.');
        _Assert.AreEqual('23:59:59', SelectText(Document, NamespaceManager, PeriodXPath + '[1]/s:endTimePeriod'), 'A period must end at the end of the day.');

        _Assert.AreEqual('2', SelectText(Document, NamespaceManager, PeriodXPath + '[2]/s:periodNumber'), 'The second period must be number 2.');
        _Assert.AreEqual(Format(DMY2Date(1, 2, Date2DMY(WorkDate(), 3) - 30), 0, 9), SelectText(Document, NamespaceManager, PeriodXPath + '[2]/s:startDatePeriod'), 'The second period must start on the first day of February.');
        _Assert.AreEqual(Format(EndingDate, 0, 9), SelectText(Document, NamespaceManager, PeriodXPath + '[2]/s:endDatePeriod'), 'The last period must end on the export ending date.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashRoundingIsReportedInTheRoundingElement()
    var
        CashPaymentMethod: Record "NPR POS Payment Method";
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        TransactionXPath: Text;
    begin
        // [SCENARIO] PR review: SKAT XSD v1.0.4 and technical description v2.0 section 6.7 record rounding in its own rounding element.
        // As a ctLine the rounding counted as revenue, and the ctLines no longer added up to transAmntIn.
        Initialize();

        // [GIVEN] A sale of an item at 99.95 paid with 100.00 in cash, with a 0.05 rounding line
        CreatePaymentMethod(CashPaymentMethod, Enum::"NPR Payment Processing Type"::CASH);
        CreateFiscalSale(POSEntry, 'DKCT-RNDEL', '', 99.95);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 99.95, 79.96);
        AddSalesLine(POSEntry, 20000, SalesLine.Type::Rounding, '', 1, 0.05, 0.05, 'Rounding');
        AddPaymentLine(POSEntry, 10000, CashPaymentMethod.Code, 100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Only the item is a ctLine, and the rounding amount is in the rounding element between the lines and the payment
        TransactionXPath := TransactionXPathFor(POSEntry);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, TransactionXPath + '/s:ctLine'), 'A rounding line must not be exported as a ctLine.');
        _Assert.AreEqual('0.05', SelectText(Document, NamespaceManager, TransactionXPath + '/s:rounding/s:roundingAmnt'), 'roundingAmnt must be the rounding amount.');
        _Assert.IsTrue(
            ChildNames(Document, NamespaceManager, TransactionXPath).Contains('ctLine,rounding,payment'),
            'The rounding element must follow the ctLines and precede the payments, as in the XSD sequence.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PayoutFromTheDrawerIsReportedAsOutPayment()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: code list v1.3.0 has 11010 (Out Payment) for money the company takes out of the drawer. It is not a return.
        Initialize();

        // [GIVEN] A payout of 2000 from the drawer
        CreateFiscalSale(POSEntry, 'DKCT-PAYOUT', '', -2000);
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Payout, 'PAYOUTACC', -1, -2000, -2000, 'Payout');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to Out Payment
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11010');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PayInToTheDrawerIsReportedAsInPayment()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: code list v1.3.0 has 11011 (In Payment) for money the company puts into the drawer. It is not a sale.
        Initialize();

        // [GIVEN] A pay-in of 500 to the drawer posted to a G/L account
        CreateFiscalSale(POSEntry, 'DKCT-PAYIN', '', 500);
        AddSalesLine(POSEntry, 10000, SalesLine.Type::"G/L Account", 'PAYINACC', 1, 500, 500, 'Pay-in');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to In Payment
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11011');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CustomerPaymentOnAccountIsReportedAsReceivingPayment()
    var
        SalesLine: Record "NPR POS Entry Sales Line";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: code list v1.3.0 has 11005 (Receiving payment) for a customer paying into their account. It is not a sale.
        Initialize();

        // [GIVEN] A customer paying 300 on account
        CreateFiscalSale(POSEntry, 'DKCT-ONACC', '', 300);
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Customer, 'CUSTDEP', 1, 300, 300, 'Customer deposit');

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to Receiving payment
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11005');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleWithAReturnedItemIsReportedAsCreditSaleAndReturn()
    var
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: code list v1.3.0 has 11017 (Credit sale and return), the credit counterpart of 11016.
        Initialize();

        // [GIVEN] A credit sale that sells one item and takes another back
        CreateFiscalSale(POSEntry, 'DKCT-CREDRET', '', 125);
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Credit Sale";
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), 2, 250, 200);
        AddItemLine(POSEntry, 20000, CreateItemNo(), -1, -125, -100);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction type maps to Credit sale and return
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11017');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnsignedTransactionIsReportedBeforeTheExport()
    var
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        // [SCENARIO] PR review: signature guideline v1.5.2 section 2.3 requires a signature on every exported cashtransaction, and the XSD makes signature mandatory.
        // A fiscal sale on a DK unit without a signature (e.g. one from before DK fiscalization was set up) made the export complete with a file SKAT rejects.
        Initialize();

        // [GIVEN] A fiscal sale on a DK fiscal POS unit that was never signed, on a day no other test uses
        CreateDKAuditSetup(POSUnit);
        CreateFiscalPOSEntry(POSUnit."POS Store Code", POSUnit."No.", _TestDate, 'DKCT-NOSIGN', 125);

        // [WHEN] The export is started for that day and the user declines to export a file that will not pass SKAT's validation
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm('DKCT-NOSIGN has no digital signature', false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned about the unsigned sale, and no file was generated
        AssertAllConfirmsRaised();
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        _Assert.IsTrue(SAFTExportLine.IsEmpty(), 'No SAF-T file must be generated when the user declines.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure MissingTerminalReferenceIsReportedBeforeTheExport()
    var
        DankortPaymentMethod: Record "NPR POS Payment Method";
        DKPOSPaymMethMapping: Record "NPR DK POS Paym. Meth. Mapping";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: technical description v2.0 section 6.8 makes paymentRefID mandatory for integrated 12002, 12003 and 12011 payments.
        // Without a reference the element was silently dropped.
        Initialize();

        // [GIVEN] A signed sale on a DK fiscal POS unit, paid by Dankort with no terminal transaction on record, on a day no other test uses
        CreatePaymentMethod(DankortPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        DKPOSPaymMethMapping."POS Payment Method Code" := DankortPaymentMethod.Code;
        DKPOSPaymMethMapping."SAF-T Payment Type" := DKPOSPaymMethMapping."SAF-T Payment Type"::"Debit Card";
        DKPOSPaymMethMapping.Insert();
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-NOREF');
        AddPaymentLine(POSEntry, 10000, DankortPaymentMethod.Code, 125);

        // [WHEN] The export is started, the user is warned about the missing reference and chooses to export anyway
        EnqueueConfirm('DKCT-NOREF has a ' + DankortPaymentMethod.Code + ' payment without', true);
        RunExport(Document, NamespaceManager);

        // [THEN] The file is still generated with the payment
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:payment'), 'The payment must still be exported.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TransactionSignedWithAReplacedCertificateIsReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
    begin
        // [SCENARIO] PR review: certificateData is mandatory in the XSD. COM-2000: a certificate replaced without being archived cannot be exported.
        // A sale signed before the certificate was replaced was exported without certificateData and nothing told the user.
        Initialize();

        // [GIVEN] A sale signed on a DK fiscal POS unit, after which the signing certificate is replaced without being archived, on a day no other test uses
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-OLDCERT');
        _LibraryDKFiscal.StoreExistingRSA2048SigningCertificate();

        // [WHEN] The export is started for that day and the user declines
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm('DKCT-OLDCERT was signed with the certificate with thumbprint ' + _LibraryDKFiscal.GetRSA3072TestCertThumbprint(), false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned about the sale whose certificate cannot be exported
        AssertAllConfirmsRaised();

        // Later tests in this codeunit export sales signed with the original certificate.
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VATCodeUsedForZeroRatedAndVATLiableLinesIsReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        StandardVATPostingSetup: Record "VAT Posting Setup";
        ZeroVATPostingSetup: Record "VAT Posting Setup";
    begin
        // [SCENARIO] PR review: Business Central only keeps one VAT % per VAT identifier within a VAT business posting group.
        // An identifier set up at 25 % in one group and 0 % in another got the standard VAT code of whichever line was read first.
        Initialize();

        // [GIVEN] One VAT identifier set up at 25 % in one VAT business posting group and at 0 % in another
        CreateVATPostingSetup(StandardVATPostingSetup, 25);
        CreateVATPostingSetup(ZeroVATPostingSetup, 0);
        ZeroVATPostingSetup."VAT Identifier" := StandardVATPostingSetup."VAT Identifier";
        ZeroVATPostingSetup.Modify();

        // [GIVEN] A signed sale on a DK fiscal POS unit with a line under each setup, on a day no other test uses
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-MIXEDVAT');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(POSEntry, 10000, StandardVATPostingSetup);
        AddItemLine(POSEntry, 20000, CreateItemNo(), 1, 50, 50);
        SetLineVAT(POSEntry, 20000, ZeroVATPostingSetup);

        // [WHEN] The export is started for that day and the user declines
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(StandardVATPostingSetup."VAT Identifier" + ' is used for both zero-rated and VAT-liable lines', false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned that the identifier cannot be mapped to one standard VAT code
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VATCodeUsedAtTwoRatesOnAUnitWithoutDKAuditIsReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        StandardVATPostingSetup: Record "VAT Posting Setup";
        ZeroVATPostingSetup: Record "VAT Posting Setup";
    begin
        // [SCENARIO] PR review: the file holds the fiscal sales of every POS unit, but the VAT code check only looked at DK audited units.
        // A unit without the DK audit profile could make the export map an identifier to the wrong standard VAT code without a warning.
        Initialize();

        // [GIVEN] One VAT identifier set up at 25 % in one VAT business posting group and at 0 % in another
        CreateVATPostingSetup(StandardVATPostingSetup, 25);
        CreateVATPostingSetup(ZeroVATPostingSetup, 0);
        ZeroVATPostingSetup."VAT Identifier" := StandardVATPostingSetup."VAT Identifier";
        ZeroVATPostingSetup.Modify();

        // [GIVEN] A fiscal sale on a POS unit without the DK audit profile, with a line under each setup, on a day no other test uses
        CreateFiscalSale(POSEntry, 'DKCT-NODKVAT', '', 125);
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(POSEntry, 10000, StandardVATPostingSetup);
        AddItemLine(POSEntry, 20000, CreateItemNo(), 1, 50, 50);
        SetLineVAT(POSEntry, 20000, ZeroVATPostingSetup);

        // [WHEN] The export is started for that day and the user declines
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(StandardVATPostingSetup."VAT Identifier" + ' is used for both zero-rated and VAT-liable lines', false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned that the identifier cannot be mapped to one standard VAT code
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LineWithoutVATIdentifierIsReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        // [SCENARIO] PR review: VAT Identifier is optional on VAT Posting Setup and is copied onto POS lines as it is.
        // A line without one was exported without vatCode, and when no line had one the mandatory vatCodeDetails section was left out without a warning.
        Initialize();

        // [GIVEN] A VAT posting setup without a VAT identifier
        CreateVATPostingSetup(VATPostingSetup, 25);
        VATPostingSetup."VAT Identifier" := '';
        VATPostingSetup.Modify();

        // [GIVEN] A signed sale on a DK fiscal POS unit with a line under that setup, on a day no other test uses
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, 'DKCT-NOVATID');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        SetLineVAT(POSEntry, 10000, VATPostingSetup);

        // [WHEN] The export is started for that day and the user declines
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(VATPostingSetup."VAT Prod. Posting Group" + ' have no ', false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned that the lines cannot be given a VAT code
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EventTypeIsDeclaredWithItsStandardEventCode()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EventXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.5.3 section 5.1: eventType must be declared in basics with basicType 13 and a predefined event code (code list v1.2.1).
        Initialize();

        // [GIVEN] A POS unit where an employee logged in and opened the cash drawer
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::SIGN_IN, 0, '', CreateDateTime(_TestDate, 090000T));
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::MANUAL_DRAWER_OPEN, 0, '', CreateDateTime(_TestDate, 091000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Each event type is declared as a standard event code: 13003 for log in, 13005 for opening the drawer
        EventXPath := CashRegisterXPath(POSUnit."No.") + '/s:event';
        _Assert.AreEqual(2, CountNodes(Document, NamespaceManager, EventXPath), 'Each audit log entry of the unit must be exported as an event.');
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, EventXPath + '[s:eventTime=''09:00:00'']/s:eventType'), '13', '13003');
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, EventXPath + '[s:eventTime=''09:10:00'']/s:eventType'), '13', '13005');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReturnReceiptEventReferencesItsTransaction()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EventXPath: Text;
    begin
        // [SCENARIO] Code list v1.2.1: a receipt for a return is event 13013, and v1.5.3 section 5.1 requires transID for it.
        Initialize();

        // [GIVEN] A finished return sale
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKEV-RETURN', -125);
        FindFiscalEntry(POSEntry, 'DKEV-RETURN');
        AddItemLine(POSEntry, 10000, CreateItemNo(), -1, -125, -100);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 120000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The event is a return receipt and references the transaction
        EventXPath := CashRegisterXPath(POSUnit."No.") + '/s:event';
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, EventXPath + '/s:eventType'), '13', '13013');
        _Assert.AreEqual(POSEntry."Fiscal No.", SelectText(Document, NamespaceManager, EventXPath + '/s:transID'), 'transID must reference the transaction.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportIsExportedAsAZReportEvent()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        ZReport: Record "NPR POS Workshift Checkpoint";
        CompanyInformation: Record "Company Information";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EventXPath: Text;
        ReportXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.5.3 section 5.2: each Z report taken in the export period is an event 13009 carrying an eventReport.
        Initialize();

        // [GIVEN] A POS unit with a Z report, which the audit log also records as the end of the workshift
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::WORKSHIFT_END, ZReport."POS Entry No.", '', CreateDateTime(_TestDate, 180000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The Z report is one event, declared as event code 13009
        EventXPath := CashRegisterXPath(POSUnit."No.") + '/s:event';
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, EventXPath), 'The Z report must be exported once, not again as the end of the workshift.');
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, EventXPath + '/s:eventType'), '13', '13009');
        _Assert.AreEqual('18:00:00', SelectText(Document, NamespaceManager, EventXPath + '/s:eventTime'), 'The event time is the time of the Z report.');

        // [THEN] A Z report taken without a salesperson is assigned to the system employee, since the XSD requires empID
        _Assert.AreEqual('SYSTEM', SelectText(Document, NamespaceManager, EventXPath + '/s:empID'), 'empID is mandatory on every event.');

        // [THEN] The eventReport identifies the report, the company and the cash register
        CompanyInformation.Get();
        ReportXPath := EventXPath + '/s:eventReport';
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportID'), 'The first Z report of the register is number 1.');
        _Assert.AreEqual('Z report', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportType'), 'reportType must be "Z report".');
        _Assert.AreEqual(CompanyInformation."VAT Registration No.", SelectText(Document, NamespaceManager, ReportXPath + '/s:companyIdent'), 'companyIdent must be the CVR number.');
        _Assert.AreEqual(Format(_TestDate, 0, 9), SelectText(Document, NamespaceManager, ReportXPath + '/s:reportDate'), 'reportDate is the date of the Z report.');
        _Assert.AreEqual('18:00:00', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTime'), 'reportTime is the time of the Z report.');
        _Assert.AreEqual(POSUnit."No.", SelectText(Document, NamespaceManager, ReportXPath + '/s:registerID'), 'registerID is the POS unit.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportWithoutActivityFollowsTheSchemaWithZerosAndNone()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.5.3 section 5.2: mandatory report elements are present in schema order, 0 when there is nothing to report,
        // and "NONE" for payments (5.9, 5.11), line corrections (5.18) and other corrections (5.22).
        Initialize();

        // [GIVEN] A Z report on a POS unit that sold nothing
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The report holds every mandatory element, in schema order
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport';
        _Assert.AreEqual(
            'reportID,reportType,companyIdent,companyName,reportDate,reportTime,registerID,reportTotalCashSales,reportArtGroups,reportPayments,reportEmpPayments,' +
            'reportCashSalesVat,reportOpeningChangeFloat,reportReceiptNum,reportOpenCashBoxNum,reportReceiptCopyNum,reportReceiptCopyAmnt,' +
            'reportReceiptProformaNum,reportReceiptProformaAmnt,reportReturnNum,reportReturnAmnt,reportDiscountNum,reportDiscountAmnt,' +
            'reportVoidTransNum,reportVoidTransAmnt,reportCorrLines,reportPriceInquiries,reportOtherCorrs,reportReceiptDeliveryNum,' +
            'reportReceiptDeliveryAmnt,reportTrainingNum,reportTrainingAmnt,reportGrandTotalSales,reportGrandTotalReturn,reportGrandTotalSalesNet',
            ChildNames(Document, NamespaceManager, ReportXPath), 'eventReport must follow the schema sequence.');

        // [THEN] Counts and amounts are 0, and payments and corrections are NONE
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), 'No sales.');
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReceiptNum'), 'No receipts.');
        _Assert.AreEqual('NONE', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportPayments/s:reportPayment/s:paymentType'), 'No payments.');
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportPayments/s:reportPayment/s:paymentNum'), 'No payments.');
        _Assert.AreEqual('NONE', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportEmpPayments/s:reportEmpPayment/s:paymentType'), 'No payments.');
        _Assert.AreEqual('SYSTEM', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportEmpPayments/s:reportEmpPayment/s:empID'), 'empID is mandatory, also with no payments and no salesperson.');
        _Assert.AreEqual('NONE', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportCorrLines/s:reportCorrLine/s:corrLineType'), 'No line corrections.');
        _Assert.AreEqual('NONE', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportOtherCorrs/s:reportOtherCorr/s:otherCorrType'), 'No other corrections.');
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportPriceInquiries/s:reportPriceInquiry/s:priceInquiryNum'), 'No price look-ups.');
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportArtGroups/s:reportArtGroup/s:artGroupNum'), 'No article group sales.');
        AssertBasic(
            Document, NamespaceManager,
            SelectText(Document, NamespaceManager, ReportXPath + '/s:reportArtGroups/s:reportArtGroup/s:artGroupID'), '04', '');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportSummarisesTheSalesSinceThePreviousZReport()
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        CashPaymentMethod: Record "NPR POS Payment Method";
        ItemCategoryCode: Code[20];
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
        ArtGroupXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.5.3 section 5.2: a Z report covers the transactions since the previous Z report.
        Initialize();

        // [GIVEN] Two Z reports on one POS unit, with a sale before the first and a sale, a return line, a discount and a cancelled sale between them
        CreateTwoZReportsWithSales(POSUnit, CashPaymentMethod, ItemCategoryCode);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The second Z report is number 2 and counts only the sales after the first Z report
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        _Assert.AreEqual('250', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), 'Total cash sales are the sold items since the previous Z report.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReceiptNum'), 'One receipt since the previous Z report.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReturnNum'), 'One returned line.');
        _Assert.AreEqual('-50', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReturnAmnt'), 'Returns amount, negative as in the SKAT example.');
        _Assert.AreEqual('2', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportDiscountNum'), 'Two discounted lines. The line copied from a sales order is not part of the sale.');
        _Assert.AreEqual('8.32', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportDiscountAmnt'), 'Each line discount is rounded to 2 decimals, as SKAT''s XSD allows no more.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportVoidTransNum'), 'One cancelled sale.');
        _Assert.AreEqual('30', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportVoidTransAmnt'), 'Amount of the cancelled sale, from the audit log.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, ReportXPath + '/s:reportCorrLines/s:reportCorrLine[s:corrLineType=''Cancelled line'']'), 'A cancelled sale is a void, not a line correction.');

        // [THEN] The sold items are reported under their article group, which is declared in basics
        ArtGroupXPath := ReportXPath + '/s:reportArtGroups/s:reportArtGroup';
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, ArtGroupXPath), 'One article group was sold.');
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, ArtGroupXPath + '/s:artGroupID'), '04', '');
        _Assert.AreEqual('2', SelectText(Document, NamespaceManager, ArtGroupXPath + '/s:artGroupNum'), 'Quantity sold in the article group.');
        _Assert.AreEqual('250', SelectText(Document, NamespaceManager, ArtGroupXPath + '/s:artGroupAmnt'), 'Amount sold in the article group.');

        // [THEN] The line copied from a sales order is not a line of the cash transaction either
        FindFiscalEntry(POSEntry, CopyStr(POSUnit."No.", 1, 10) + '-2');
        _Assert.AreEqual(2, CountNodes(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:ctLine'), 'Only the sold and the returned line are ctLines.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportBreaksDownPaymentsAndVAT()
    var
        POSUnit: Record "NPR POS Unit";
        CashPaymentMethod: Record "NPR POS Payment Method";
        Salesperson: Record "Salesperson/Purchaser";
        ItemCategoryCode: Code[20];
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
        PaymentXPath: Text;
        VATXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.5.3 sections 5.9, 5.11 and 5.14: payments by means of payment, by employee, and sales by VAT rate.
        Initialize();

        // [GIVEN] Two Z reports with a cash sale between them
        CreateTwoZReportsWithSales(POSUnit, CashPaymentMethod, ItemCategoryCode);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The payment is reported under its means of payment, which is declared in basics
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        PaymentXPath := ReportXPath + '/s:reportPayments/s:reportPayment';
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, PaymentXPath), 'One means of payment was used.');
        _Assert.AreEqual(CashPaymentMethod.Code, SelectText(Document, NamespaceManager, PaymentXPath + '/s:paymentType'), 'paymentType is the payment method.');
        AssertBasic(Document, NamespaceManager, CashPaymentMethod.Code, '12', '12001');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, PaymentXPath + '/s:paymentNum'), 'One payment.');
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, PaymentXPath + '/s:paymentAmnt'), 'Payment amount.');

        // [THEN] The payment is also reported for the salesperson of the sale
        Salesperson.Get(SelectText(Document, NamespaceManager, ReportXPath + '/s:reportEmpPayments/s:reportEmpPayment/s:empID'));
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportEmpPayments/s:reportEmpPayment/s:paymentAmnt'), 'Payment amount per employee.');

        // [THEN] Sales and VAT are reported by VAT rate, net of the return
        VATXPath := ReportXPath + '/s:reportCashSalesVat/s:reportCashSaleVat[s:vatPerc=''25'']';
        _Assert.AreEqual('160', SelectText(Document, NamespaceManager, VATXPath + '/s:cashSaleAmnt'), 'Sales excluding VAT at 25 %.');
        _Assert.AreEqual('40', SelectText(Document, NamespaceManager, VATXPath + '/s:vatAmnt'), 'VAT at 25 %.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportCountsDrawerOpeningsCopiesAndGrandTotals()
    var
        POSUnit: Record "NPR POS Unit";
        CashPaymentMethod: Record "NPR POS Payment Method";
        ItemCategoryCode: Code[20];
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
    begin
        // [SCENARIO] SKAT technical description v1.5.3 section 5.2: drawer openings, copy receipts, opening float and running grand totals.
        Initialize();

        // [GIVEN] Two Z reports, with drawer openings and a receipt copy logged before and after the first one
        CreateTwoZReportsWithSales(POSUnit, CashPaymentMethod, ItemCategoryCode);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Only the manual and automatic drawer openings and the copy since the first Z report are counted
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        _Assert.AreEqual('2', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportOpenCashBoxNum'), 'Manual and automatic drawer openings since the previous Z report.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReceiptCopyNum'), 'One copy receipt.');
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReceiptCopyAmnt'), 'Amount of the copied receipt.');

        // [THEN] The opening float is the float of the Z report's local currency cash bins
        _Assert.AreEqual('500', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportOpeningChangeFloat'), 'Opening float of the Z report''s local currency cash bins.');

        // [THEN] Grand totals run over all the register's sales: 999 before the first Z report, then 250 (200 and the 50 returned)
        _Assert.AreEqual('1249', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportGrandTotalSales'), 'Running grand total of sales.');
        _Assert.AreEqual('-50', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportGrandTotalReturn'), 'Running grand total of returns.');
        _Assert.AreEqual('1199', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportGrandTotalSalesNet'), 'Grand total net is sales less returns.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EventWithoutSalespersonIsAssignedToTheSystemEmployee()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] SAF-T.xsd v1.0.4: empID is mandatory on every event and must refer to an employee in the file.
        Initialize();

        // [GIVEN] A POS unit locked by the system, with no salesperson logged on
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::UNIT_LOCK, 0, '', CreateDateTime(_TestDate, 090000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The event is assigned to the system employee, which is exported once in employees
        _Assert.AreEqual('SYSTEM', SelectText(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event/s:empID'), 'empID is mandatory on every event.');
        _Assert.AreEqual(
            1, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:employees/s:employee[s:empID=''SYSTEM'']'),
            'The system employee must be declared once in employees.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GrandTotalLogEntriesAreNotExportedAsEvents()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] Every finished sale also writes a GRANDTOTAL audit log entry. It is internal bookkeeping, and the sale is already its own event.
        Initialize();

        // [GIVEN] A finished sale with its sale end and grand total audit log entries
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKEV-GT', 125);
        FindFiscalEntry(POSEntry, 'DKEV-GT');
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::GRANDTOTAL, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 120000T));
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 120000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Only the sale end is an event
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event'), 'The grand total log entry must not be exported as an event.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ParkedSaleIsAnOtherEventWithoutTransaction()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EventXPath: Text;
    begin
        // [SCENARIO] Codes 13010/13011 (suspend/resume) require transID (v2.0 section 5.1), but a parked sale has no transaction yet.
        // SKAT's validator rejects 13010/13011 without transID, so parking is reported as 13999 Other.
        Initialize();

        // [GIVEN] A parked sale, logged on a system entry without a fiscal no.
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::SALE_PARK, 0, '', CreateDateTime(_TestDate, 120000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The event is declared as 13999 and needs no transID
        EventXPath := CashRegisterXPath(POSUnit."No.") + '/s:event';
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, EventXPath + '/s:eventType'), '13', '13999');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VoidReceiptWithoutFiscalNoReferencesTheCancelledSale()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EventXPath: Text;
    begin
        // [SCENARIO] Code 13028 (void receipt) requires transID. A cancelled sale only gets a fiscal no. when the audit profile fills it for all entries.
        Initialize();

        // [GIVEN] A cancelled sale without a fiscal no.
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        POSEntry.Init();
        POSEntry."POS Store Code" := POSStore.Code;
        POSEntry."POS Unit No." := POSUnit."No.";
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Cancelled Sale";
        POSEntry."Entry Date" := _TestDate;
        POSEntry."Document No." := 'DKEV-VOID';
        POSEntry.Insert();
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::CANCEL_SALE_END, POSEntry."Entry No.", '', CreateDateTime(_TestDate, 120000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The void receipt event references the cancelled sale by its document no.
        EventXPath := CashRegisterXPath(POSUnit."No.") + '/s:event';
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, EventXPath + '/s:eventType'), '13', '13028');
        _Assert.AreEqual('DKEV-VOID', SelectText(Document, NamespaceManager, EventXPath + '/s:transID'), 'transID is mandatory for a void receipt.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportTotalReconcilesWithTheExportedTransactions()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSEntry: Record "NPR POS Entry";
        SalesLine: Record "NPR POS Entry Sales Line";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
    begin
        // [SCENARIO] SKAT supplier FAQ question 19 and SKAT's validator (ufst-xml-validation v1.0.9): totalCashSaleAmnt must equal
        // the sum of the register's cash transactions since the previous Z report, for transaction types 11001, 11002, 11004, 11005, 11006,
        // 11009, 11012, 11013, 11015, 11016 and 11017, plus the absolute returns amount.
        Initialize();

        // [GIVEN] Between two Z reports: a sale of an item (100) and a G/L line (50), a customer payment of 300,
        // a payout of 40 from the drawer (11010, not counted), and a return of 40
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 080000T), ZReport);

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKZT-SALE', 150);
        FindFiscalEntry(POSEntry, 'DKZT-SALE');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 100, 80);
        AddSalesLine(POSEntry, 20000, SalesLine.Type::"G/L Account", 'DKZTGL', 1, 50, 40, 'Service');
        UpdateEntryItemTotals(POSEntry);

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKZT-CUST', 300);
        FindFiscalEntry(POSEntry, 'DKZT-CUST');
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Customer, 'DKZTCUST', 1, 300, 300, 'Payment on account');

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKZT-OUT', -40);
        FindFiscalEntry(POSEntry, 'DKZT-OUT');
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Payout, 'DKZTPAY', 1, -40, -40, 'Payout');

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKZT-RET', -40);
        FindFiscalEntry(POSEntry, 'DKZT-RET');
        AddItemLine(POSEntry, 10000, CreateItemNo(), -1, -40, -32);
        UpdateEntryItemTotals(POSEntry);

        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The second Z report's total is what SKAT's validator computes from the file
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        _Assert.AreEqual(
            FormatValidatorTotal(Document, NamespaceManager, POSUnit."No.", ReportXPath),
            SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), 'totalCashSaleAmnt must reconcile with the transactions.');
        _Assert.AreEqual('450', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), '150 + 300 - 40 + 40.');
        _Assert.AreEqual('-40', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReturnAmnt'), 'Returns amount.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GrandTotalsRunOverTheRegistersWholeHistory()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSEntry: Record "NPR POS Entry";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        FirstReportXPath: Text;
        SecondReportXPath: Text;
        FirstGrandTotal: Decimal;
        SecondGrandTotal: Decimal;
        SecondTotal: Decimal;
    begin
        // [SCENARIO] SKAT technical description v2.0 section 5.2 and SKAT's validator: reportGrandTotalSales is the previous Z report's
        // grand total plus this Z report's totalCashSaleAmnt, accumulated from 0, credit sales included.
        Initialize();

        // [GIVEN] A sale of 1000 and a Z report 10 days before the export period
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate - 10, 'DKGT-OLD', 1000);
        FindFiscalEntry(POSEntry, 'DKGT-OLD');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 1000, 800);
        UpdateEntryItemTotals(POSEntry);
        CreateZReport(POSUnit, CreateDateTime(_TestDate - 10, 180000T), ZReport);

        // [GIVEN] In the export period: a sale of 200 and a Z report, then a credit sale of 300, a return of 50 and a Z report
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKGT-SALE', 200);
        FindFiscalEntry(POSEntry, 'DKGT-SALE');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 200, 160);
        UpdateEntryItemTotals(POSEntry);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 120000T), ZReport);

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKGT-CREDIT', 300);
        FindFiscalEntry(POSEntry, 'DKGT-CREDIT');
        POSEntry."Starting Time" := 130000T;
        POSEntry.Modify();
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Credit Sale";
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 300, 240);
        UpdateEntryItemTotals(POSEntry);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKGT-RET', -50);
        FindFiscalEntry(POSEntry, 'DKGT-RET');
        POSEntry."Starting Time" := 130000T;
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), -1, -50, -40);
        UpdateEntryItemTotals(POSEntry);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported for the period
        RunExport(Document, NamespaceManager);

        // [THEN] The first Z report in the file carries the grand total of all earlier sales
        FirstReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        SecondReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''3'']';
        _Assert.AreEqual('1200', SelectText(Document, NamespaceManager, FirstReportXPath + '/s:reportGrandTotalSales'), 'Grand total since the first sale of the register.');

        // [THEN] The second adds its own total, credit sale included, and the chain SKAT checks holds
        _Assert.AreEqual('1500', SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportGrandTotalSales'), '1200 + 300 - 50 + 50.');
        _Assert.AreEqual('-50', SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportGrandTotalReturn'), 'Grand total of returns.');
        _Assert.AreEqual('1450', SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportGrandTotalSalesNet'), 'Grand total net is sales less returns.');
        Evaluate(FirstGrandTotal, SelectText(Document, NamespaceManager, FirstReportXPath + '/s:reportGrandTotalSales'), 9);
        Evaluate(SecondGrandTotal, SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportGrandTotalSales'), 9);
        Evaluate(SecondTotal, SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), 9);
        _Assert.AreEqual(FirstGrandTotal, SecondGrandTotal - SecondTotal, 'Grand total minus total must be the previous grand total.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportTimeIsTheTimeOfItsBalancingEntry()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        BalancingPOSEntry: Record "NPR POS Entry";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EventXPath: Text;
    begin
        // [SCENARIO] SKAT's validator matches transactions to a Z report by transDate/transTime, which are the POS unit's local time.
        // The Z report must use the same clock: the date and time of its balancing entry, not the server timestamp of the checkpoint.
        Initialize();

        // [GIVEN] A Z report whose balancing entry was created at 17:55 local time
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);
        BalancingPOSEntry.Get(ZReport."POS Entry No.");
        BalancingPOSEntry."Starting Time" := 175500T;
        BalancingPOSEntry.Modify();

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The event and the report are dated by the balancing entry
        EventXPath := CashRegisterXPath(POSUnit."No.") + '/s:event';
        _Assert.AreEqual('17:55:00', SelectText(Document, NamespaceManager, EventXPath + '/s:eventTime'), 'eventTime is the local time of the Z report.');
        _Assert.AreEqual('17:55:00', SelectText(Document, NamespaceManager, EventXPath + '/s:eventReport/s:reportTime'), 'reportTime is the local time of the Z report.');
        _Assert.AreEqual(Format(_TestDate, 0, 9), SelectText(Document, NamespaceManager, EventXPath + '/s:eventReport/s:reportDate'), 'reportDate is the local date of the Z report.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PlaceholderZReportWithoutBalancingEntryIsNotExported()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSEntry: Record "NPR POS Entry";
        PlaceholderZReport: Record "NPR POS Workshift Checkpoint";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
    begin
        // [SCENARIO] PR review: starting a POS unit for the first time, or setting a float on the Payment Bins page, inserts a closed Z report
        // checkpoint with no balancing entry (POS Entry No. = 0). It is not a Z report. Exported, it had no upper bound, and the next Z report
        // started from entry 1, so the register's sales were counted twice in the grand total.
        Initialize();

        // [GIVEN] A placeholder Z report checkpoint, a sale of 200, a Z report, and a later sale of 300 that no Z report covers yet
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        PlaceholderZReport.Init();
        PlaceholderZReport."POS Unit No." := POSUnit."No.";
        PlaceholderZReport.Type := PlaceholderZReport.Type::ZREPORT;
        PlaceholderZReport.Open := false;
        PlaceholderZReport."Created At" := CreateDateTime(_TestDate, 080000T);
        PlaceholderZReport."POS Entry No." := 0;
        PlaceholderZReport.Insert();

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKPH-SALE', 200);
        FindFiscalEntry(POSEntry, 'DKPH-SALE');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 200, 160);
        UpdateEntryItemTotals(POSEntry);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKPH-LATER', 300);
        FindFiscalEntry(POSEntry, 'DKPH-LATER');
        POSEntry."Starting Time" := 190000T;
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 300, 240);
        UpdateEntryItemTotals(POSEntry);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Only the real Z report is exported, as the register's first, covering only the sale before it
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event'), 'The placeholder checkpoint must not be exported as a Z report.');
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport';
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportID'), 'The placeholder does not count as a Z report.');
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), 'The Z report covers the sale before it, not the later one.');
        _Assert.AreEqual('200', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportGrandTotalSales'), 'Each sale is counted once in the grand total.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PayoutFromTheDrawerIsNotAReturnReceiptEvent()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        SalesLine: Record "NPR POS Entry Sales Line";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: a payout from the drawer ends with DIRECT_SALE_END and a negative total, but its transaction is 11010 Out payment,
        // so its event must not claim it is 13013 Return receipt.
        Initialize();

        // [GIVEN] A payout of 40 from the drawer, logged as the end of a direct sale
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKEV-PAYOUT', -40);
        FindFiscalEntry(POSEntry, 'DKEV-PAYOUT');
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Payout, 'DKEVPAY', 1, -40, -40, 'Payout');
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 120000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The event is a finished receipt, 13012
        AssertBasic(
            Document, NamespaceManager,
            SelectText(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventType'), '13', '13012');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportCorrectedLinesCarryTheirAmount()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        CorrLineXPath: Text;
    begin
        // [SCENARIO] PR review: the DK audit handler logs the amount of cancelled sales and deleted lines in the audit log's additional information.
        // A deleted line is a line correction (corrLineAmnt, SKAT technical description v2.0 section 5.18). A cancelled sale is a voided transaction (reportVoidTransAmnt).
        Initialize();

        // [GIVEN] Two cancelled sales of 450 and 50.5 and one deleted line of 25 before a Z report
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateCancelledSale(POSUnit, '450', CreateDateTime(_TestDate, 120000T));
        CreateCancelledSale(POSUnit, '50.5', CreateDateTime(_TestDate, 123000T));
        InsertAuditLogWithInfo(POSUnit."No.", POSAuditLog."Action Type"::DELETE_POS_SALE_LINE, '25', CreateDateTime(_TestDate, 130000T));
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The cancelled sales are reported as voided transactions and only the deleted line as a line correction
        _Assert.AreEqual('500.5', SelectText(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport/s:reportVoidTransAmnt'), 'Amount of the cancelled sales.');
        CorrLineXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport/s:reportCorrLines/s:reportCorrLine';
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CorrLineXPath), 'Only the deleted line is a line correction.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, CorrLineXPath + '[s:corrLineType=''Deleted line'']/s:corrLineNum'), 'One deletion.');
        _Assert.AreEqual('25', SelectText(Document, NamespaceManager, CorrLineXPath + '[s:corrLineType=''Deleted line'']/s:corrLineAmnt'), 'Amount of the deletion.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeletedSaleLineIsLoggedWithItsAmount()
    var
        Item: Record Item;
        POSAuditLog: Record "NPR POS Audit Log";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SaleLinePOS: Record "NPR POS Sale Line";
        DeletePOSLineAction: Codeunit "NPR POSAction: Delete POS Line";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Context: Codeunit "NPR POS JSON Helper";
        FrontEnd: Codeunit "NPR POS Front End Management";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSession: Codeunit "NPR POS Session";
        POSSetup: Codeunit "NPR POS Setup";
        Initialized: Boolean;
        IsLogged: Boolean;
        LineDeleted: Boolean;
        LineAmount: Decimal;
        LoggedAmount: Decimal;
        OriginalWorkDate: Date;
        LoggedInformation: Text;
    begin
        // [SCENARIO] PR review: the Z report's corrLineAmnt for deleted lines needs the deleted amount, which the DK audit handler did not log.
        Initialize();
        OriginalWorkDate := WorkDate();

        // [GIVEN] A sale with one item line on a POS unit with the DK audit handler, in the sale view
        LibraryPOSMock.InitializeData(Initialized, POSUnit, POSStore);
        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, POSUnit, POSSale);
        _LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, POSUnit, POSStore);
        LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 1);
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        LineAmount := SaleLinePOS."Amount Including VAT";
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
        POSSession.ChangeViewSale();

        // [WHEN] The Delete POS Line workflow deletes the line
        POSSession.GetFrontEnd(FrontEnd, true);
        POSSession.GetSale(POSSale);
        POSSession.GetSaleLine(POSSaleLine);
        POSSession.GetPaymentLine(POSPaymentLine);
        POSSession.GetSetup(POSSetup);
        POSSaleLine.SetPosition(SaleLinePOS.GetPosition());
        DeletePOSLineAction.RunWorkflow('deleteLineAfterPreWorkflows', Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);

        // Read the results, restore WorkDate (POSSale.InsertSale sets it to Today()), and close the POS session before asserting,
        // so neither a mutated WorkDate nor an open session leaks into later tests.
        LineDeleted := not SaleLinePOS.Find();
        POSAuditLog.SetRange("Acted on POS Unit No.", POSUnit."No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DELETE_POS_SALE_LINE);
        IsLogged := POSAuditLog.FindLast();
        LoggedInformation := POSAuditLog."Additional Information";
        POSSession.ClearAll();
        WorkDate(OriginalWorkDate);

        // [THEN] The line is deleted and the audit log records the deleted amount
        _Assert.AreNotEqual(0, LineAmount, 'The item line must have an amount.');
        _Assert.IsTrue(LineDeleted, 'The Delete POS Line workflow must delete the line.');
        _Assert.IsTrue(IsLogged, 'The deletion must be logged in the audit log.');
        // Read back the way the SAF-T export reads it. Format(Decimal, 0, 9) keeps the trailing zeros the value carries, so 692.7 can be logged as 692.70.
        _Assert.IsTrue(Evaluate(LoggedAmount, LoggedInformation, 9), 'The logged amount must be an XML decimal.');
        _Assert.AreEqual(LineAmount, LoggedAmount, 'The deleted amount must be logged.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnitBalancedByAMasterUnitIsReportedBeforeTheExport()
    var
        MasterPOSUnit: Record "NPR POS Unit";
        POSEndOfDayProfile: Record "NPR POS End of Day Profile";
        POSStore: Record "NPR POS Store";
        SlavePOSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
    begin
        // [SCENARIO] PR review: with a master/slave end of day profile, a slave unit never gets a Z report of its own. Its sales are on the master's Z report,
        // which the export builds from the master's sales only. So the file has no Z report for the slave, which SKAT requires for every register.
        Initialize();

        // [GIVEN] A DK POS unit balanced by a master POS unit, with a sale on a day no other test uses
        CreateDKAuditSetup(SlavePOSUnit);
        POSStore.Get(SlavePOSUnit."POS Store Code");
        CreatePOSUnitInStore(POSStore, MasterPOSUnit);
        POSEndOfDayProfile.Init();
        POSEndOfDayProfile.Code := _LibraryUtility.GenerateRandomCode20(POSEndOfDayProfile.FieldNo(Code), Database::"NPR POS End of Day Profile");
        POSEndOfDayProfile."End of Day Type" := POSEndOfDayProfile."End of Day Type"::MASTER_SLAVE;
        POSEndOfDayProfile."Master POS Unit No." := MasterPOSUnit."No.";
        POSEndOfDayProfile.Insert();
        SlavePOSUnit."POS End of Day Profile" := POSEndOfDayProfile.Code;
        SlavePOSUnit.Modify();
        MasterPOSUnit."POS End of Day Profile" := POSEndOfDayProfile.Code;
        MasterPOSUnit.Modify();
        CreateFiscalPOSEntry(SlavePOSUnit."POS Store Code", SlavePOSUnit."No.", _TestDate, 'DKCT-SLAVE', 125);

        // [WHEN] The export is started and the user declines to export a file that will not pass SKAT's validation
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(StrSubstNo('%1 %2 is balanced by master', SlavePOSUnit.TableCaption(), SlavePOSUnit."No."), false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned that the slave unit has no Z report of its own
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnitWithZReportsButNoSalesIsReportedBeforeTheExport()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        ZReport: Record "NPR POS Workshift Checkpoint";
    begin
        // [SCENARIO] PR review: SKAT's ufst-xml-validation v1.0.9 skips only the first Z report of a register and raises EVENT_REPORT_NO_CASH_TRANS
        // for every later Z report when the register has no cash transactions in the file. Z reports are mandatory, so the export keeps them and warns.
        Initialize();

        // [GIVEN] A spare POS unit that ran end of day twice without selling anything, on a day no other test uses
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), ZReport);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The export is started and the user declines to export a file that will not pass SKAT's validation
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(StrSubstNo('%1 %2 has 2 Z reports', POSUnit.TableCaption(), POSUnit."No."), false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned about the Z reports without sales
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnitWithOneZReportAndNoSalesIsNotReportedBeforeTheExport()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: the validator only uses a register's first Z report as its starting point, so one Z report without sales passes.
        Initialize();

        // [GIVEN] A spare POS unit that ran end of day once without selling anything, on a day no other test uses
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported
        RunExportForPeriod(_TestDate, _TestDate, Document, NamespaceManager);

        // [THEN] No warning was raised before the export and the Z report is exported
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport'), 'The Z report is exported.');
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmployeesFollowTheSchemaSequence()
    var
        Employee: Record Employee;
        EmployeeSalesperson: Record "Salesperson/Purchaser";
        Salesperson: Record "Salesperson/Purchaser";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        EmployeeXPath: Text;
    begin
        // [SCENARIO] PR review: SKAT XSD v1.0.4 and ufst-xml-validation v1.0.9 key employees on empID, and employee is a sequence of
        // empID, dateOfEntry, timeOfEntry, firstName and surName, all mandatory and not empty. The export wrote emplID, and for an
        // employee without a last name it wrote firstName twice and no surName.
        Initialize();

        // [GIVEN] A salesperson without an employee, and a salesperson whose employee has a first name but no last name
        _LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        Salesperson.Name := 'DK SAF-T Seller';
        Salesperson.Modify();
        _LibraryPOSMasterData.CreateSalespersonForPOSUsage(EmployeeSalesperson);
        EmployeeSalesperson.Name := 'DK SAF-T Employee';
        EmployeeSalesperson.Modify();
        Employee.Init();
        Employee."No." := CopyStr(EmployeeSalesperson.Code, 1, MaxStrLen(Employee."No."));
        Employee."First Name" := 'Jens';
        Employee."Last Name" := '';
        Employee."Salespers./Purch. Code" := EmployeeSalesperson.Code;
        Employee.Insert();

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] Each employee has every mandatory element, in schema order, keyed on empID
        EmployeeXPath := StrSubstNo('/s:auditfile/s:company/s:employees/s:employee[s:empID=''%1'']', Salesperson.Code);
        _Assert.AreEqual(
            'empID,dateOfEntry,timeOfEntry,firstName,surName', ChildNames(Document, NamespaceManager, EmployeeXPath),
            'An employee without an Employee record must follow the XSD sequence.');
        _Assert.AreEqual(Salesperson.Name, SelectText(Document, NamespaceManager, EmployeeXPath + '/s:firstName'), 'Without an employee, firstName is the salesperson name.');
        _Assert.AreEqual(Salesperson.Name, SelectText(Document, NamespaceManager, EmployeeXPath + '/s:surName'), 'Without an employee, surName is the salesperson name.');

        EmployeeXPath := StrSubstNo('/s:auditfile/s:company/s:employees/s:employee[s:empID=''%1'']', EmployeeSalesperson.Code);
        _Assert.AreEqual(
            'empID,dateOfEntry,timeOfEntry,firstName,surName', ChildNames(Document, NamespaceManager, EmployeeXPath),
            'An employee without a last name must follow the XSD sequence.');
        _Assert.AreEqual('Jens', SelectText(Document, NamespaceManager, EmployeeXPath + '/s:firstName'), 'firstName is the employee''s first name.');
        _Assert.AreEqual(EmployeeSalesperson.Name, SelectText(Document, NamespaceManager, EmployeeXPath + '/s:surName'), 'Without a last name, surName is the salesperson name.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleDatedBeforeAnEarlierZReportIsReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        ZReport: Record "NPR POS Workshift Checkpoint";
    begin
        // [SCENARIO] PR review: the export splits sales between Z reports by POS entry no., as the Z reports were printed, while SKAT's
        // ufst-xml-validation v1.0.9 splits them by transDate and transTime. A sale synced late (external or emergency POS) gets a POS entry
        // no. after a Z report but keeps its original, earlier date and time, so the validator counts it in the wrong Z report. The export warns.
        Initialize();

        // [GIVEN] A Z report at 10:00, and then a sale registered after it but dated 09:00 the same day
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), ZReport);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKLS-LATE', 125);
        FindFiscalEntry(POSEntry, 'DKLS-LATE');
        POSEntry."Starting Time" := 090000T;
        POSEntry.Modify();

        // [WHEN] The export is started and the user declines to export a file that will not pass SKAT's validation
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(StrSubstNo('DKLS-LATE on %1 %2', POSUnit.TableCaption(), POSUnit."No."), false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned about the sale dated before the earlier Z report
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportVATBreakdownLeavesOutPayInsAndPayOuts()
    var
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SalesLine: Record "NPR POS Entry Sales Line";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        ReportXPath: Text;
    begin
        // [SCENARIO] PR review: pay-ins and payouts (11011, 11010) are left out of totalCashSaleAmnt, so reportCashSalesVat must leave them out too.
        Initialize();

        // [GIVEN] Between two Z reports: a sale of 125 at 25 % VAT and a payout of 40 from the drawer
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 080000T), ZReport);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKVP-SALE', 125);
        FindFiscalEntry(POSEntry, 'DKVP-SALE');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 125, 100);
        UpdateEntryItemTotals(POSEntry);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKVP-OUT', -40);
        FindFiscalEntry(POSEntry, 'DKVP-OUT');
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Payout, 'DKVPPAY', 1, -40, -40, 'Payout');
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The second Z report's VAT breakdown holds only the sale
        ReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        _Assert.AreEqual('125', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportTotalCashSales/s:totalCashSaleAmnt'), 'The payout is not a cash sale.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, ReportXPath + '/s:reportCashSalesVat/s:reportCashSaleVat'), 'The payout must not be in the VAT breakdown.');
        _Assert.AreEqual('100', SelectText(Document, NamespaceManager, ReportXPath + '/s:reportCashSalesVat/s:reportCashSaleVat/s:cashSaleAmnt'), 'Only the sale is in the VAT breakdown.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExchangeReceiptIsASalesReceiptEvent()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: an exchange (a sold and a returned item) is transaction 11016 Cash sale and return, so its receipt event is
        // 13012 Sales receipt, not 13013 Return receipt. Only a receipt that returns goods without selling any is a return receipt.
        Initialize();

        // [GIVEN] A finished sale of one item and return of another
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKEV-EXCH', 150);
        FindFiscalEntry(POSEntry, 'DKEV-EXCH');
        AddItemLine(POSEntry, 10000, CreateItemNo(), 1, 200, 160);
        AddItemLine(POSEntry, 20000, CreateItemNo(), -1, -50, -40);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 120000T));

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The transaction is a sale and return, and its receipt event a sales receipt
        AssertBasic(Document, NamespaceManager, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transType'), '11', '11016');
        AssertBasic(
            Document, NamespaceManager,
            SelectText(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventType'), '13', '13012');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure VoidedSaleIsCountedAndAmountedInTheSameZReport()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
        FirstReportXPath: Text;
        SecondReportXPath: Text;
    begin
        // [SCENARIO] PR review: reportVoidTransNum counted the cancelled sales between the Z reports' POS entries, but reportVoidTransAmnt summed
        // the cancel log entries between the Z reports' timestamps. A cancellation logged on one side of a Z report's timestamp and registered
        // on the other side of its POS entry was counted in one Z report and amounted in another. Both now follow the POS entries.
        Initialize();

        // [GIVEN] A Z report created at 10:00, and then a cancelled sale of 30 registered after it, whose cancellation was logged at 09:59,
        // and a sale, since SKAT's validator rejects a second Z report on a register without sales
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), ZReport);
        CreateCancelledSale(POSUnit, '30', CreateDateTime(_TestDate, 095900T));
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKVD-SALE', 125);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] The second Z report both counts the voided sale and carries its amount, and the first neither
        FirstReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''1'']';
        SecondReportXPath := CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport[s:reportID=''2'']';
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, FirstReportXPath + '/s:reportVoidTransNum'), 'The first Z report has no voided sale.');
        _Assert.AreEqual('0', SelectText(Document, NamespaceManager, FirstReportXPath + '/s:reportVoidTransAmnt'), 'The first Z report has no voided amount.');
        _Assert.AreEqual('1', SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportVoidTransNum'), 'The second Z report counts the voided sale.');
        _Assert.AreEqual('30', SelectText(Document, NamespaceManager, SecondReportXPath + '/s:reportVoidTransAmnt'), 'The second Z report carries the voided amount.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegisterWithoutActivityInThePeriodIsNotExported()
    var
        ActivePOSStore: Record "NPR POS Store";
        ActivePOSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review: every POS unit with any history got a cashregister element, also with nothing in the export period.
        // An empty cashregister passes the XSD but says nothing, and makes the file grow with every register ever used.
        Initialize();

        // [GIVEN] A POS unit with a sale and an audit log entry 10 days before the export period, and nothing in it
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate - 10, 'DKCR-OLD', 125);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::SIGN_IN, 0, '', CreateDateTime(_TestDate - 10, 090000T));

        // [GIVEN] Another POS unit with a sale in the period, so the file has a register with activity
        CreatePOSStoreAndUnit(ActivePOSStore, ActivePOSUnit);
        CreateFiscalPOSEntry(ActivePOSStore.Code, ActivePOSUnit."No.", _TestDate, 'DKCR-ACTIVE', 125);

        // [WHEN] The SAF-T file is exported for the period
        RunExport(Document, NamespaceManager);

        // [THEN] The POS unit has no cashregister element
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.")), 'A register without activity in the period must not be exported.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(ActivePOSUnit."No.")), 'The register with activity in the period must be exported.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PeriodWithoutActivityStillExportsALocationWithACashRegister()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review round 2: SAF-T.xsd v1.0.4 requires at least one location and one cashregister in it (no minOccurs="0").
        // A period without any activity (a closed or seasonal shop, or before go-live) must still give a valid file, so the registers
        // with any history are exported, as before only registers with activity in the period were.
        Initialize();

        // [GIVEN] A POS unit with a sale 10 days before the export period, and no activity on any POS unit in the period
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate - 10, 'DKCR-QUIET', 125);

        // [WHEN] The SAF-T file is exported for the period
        RunExport(Document, NamespaceManager);

        // [THEN] The file has locations, each with a cashregister, and the POS unit is one of them
        _Assert.AreNotEqual(0, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:location'), 'The XSD requires at least one location.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, '/s:auditfile/s:company/s:location[not(s:cashregister)]'), 'The XSD requires a cashregister in every location.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.")), 'The register with history is exported when no register has activity in the period.');
        _Assert.AreEqual(0, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:cashtransaction'), 'The sale before the period is not exported.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegisterWithOnlyAZReportInThePeriodIsExported()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review round 2: a register whose only activity in the period is a Z report is exported with it, since Z reports are mandatory.
        Initialize();

        // [GIVEN] A POS unit with a Z report in the period and no sales or audit log entries
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), ZReport);

        // [WHEN] The SAF-T file is exported for the period
        RunExport(Document, NamespaceManager);

        // [THEN] The register is exported with its Z report
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.")), 'The register with a Z report in the period must be exported.');
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, CashRegisterXPath(POSUnit."No.") + '/s:event/s:eventReport'), 'The Z report must be exported.');

        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleAtTheTimeOfAnEarlierZReportIsReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        ZReport: Record "NPR POS Workshift Checkpoint";
    begin
        // [SCENARIO] PR review round 2: ufst-xml-validation v1.0.9 counts a sale in a Z report when previous Z time < sale time <= Z time,
        // so a sale registered after a Z report but stamped with exactly its time is counted in that Z report by the validator.
        Initialize();

        // [GIVEN] A Z report at 10:00, and then a sale registered after it, dated 10:00 the same day
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), ZReport);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKLS-SAMETIME', 125);
        FindFiscalEntry(POSEntry, 'DKLS-SAMETIME');
        POSEntry."Starting Time" := 100000T;
        POSEntry.Modify();

        // [WHEN] The export is started and the user declines
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        EnqueueConfirm(StrSubstNo('DKLS-SAMETIME on %1 %2', POSUnit.TableCaption(), POSUnit."No."), false);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        // [THEN] The user was warned about the sale
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleAfterTheZReportIsNotReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review round 2: a sale registered and dated after a Z report belongs to the next Z report for both the export and the validator.
        Initialize();

        // [GIVEN] A Z report at 10:00, and then a sale dated one second later
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), ZReport);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKLS-AFTER', 125);
        FindFiscalEntry(POSEntry, 'DKLS-AFTER');
        POSEntry."Starting Time" := 100001T;
        POSEntry.Modify();

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] No warning was raised before the export, and the sale is exported
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, TransactionXPathFor(POSEntry)), 'The sale must be exported.');
        AssertAllConfirmsRaised();
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PayoutDatedBeforeAnEarlierZReportIsNotReportedBeforeTheExport()
    var
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SalesLine: Record "NPR POS Entry Sales Line";
        ZReport: Record "NPR POS Workshift Checkpoint";
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        // [SCENARIO] PR review round 2: ufst-xml-validation v1.0.9 leaves pay-ins and payouts (11011, 11010) out of the Z report totals,
        // so a payout dated before an earlier Z report cannot make the totals mismatch and needs no warning.
        Initialize();

        // [GIVEN] A Z report at 10:00, and then a payout registered after it but dated 09:00 the same day
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), ZReport);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, 'DKLS-PAYOUT', -40);
        FindFiscalEntry(POSEntry, 'DKLS-PAYOUT');
        AddSalesLine(POSEntry, 10000, SalesLine.Type::Payout, 'DKLSPAY', 1, -40, -40, 'Payout');
        POSEntry."Starting Time" := 090000T;
        POSEntry.Modify();

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] No warning was raised before the export, and the payout is exported
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, TransactionXPathFor(POSEntry)), 'The payout must be exported.');
        AssertAllConfirmsRaised();
    end;

    // al-runner does not save values typed on a page part before the main page's actions run, so these three tests are accepted failures there and run last, after every other test of this codeunit.
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardFinishSavesACorrectedCertificatePassword()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: a corrected certificate password typed in the DK wizard is saved on Finish when it opens the stored certificate.
        Initialize();

        // [GIVEN] An archived signing certificate stored with a password that does not open it, and the SAF-T setup filled in
        CreateDKAuditSetup(POSUnit);
        SetSAFTSenderAndContact();
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup.ArchiveSigningCertificate();
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [WHEN] The correct password is typed on the certificate step and the wizard is finished without uploading the certificate again
        OpenDKWizardOnCertificateStep(Wizard);
        Wizard.DKCertUploadPage."Signing Certificate Password".SetValue(_LibraryDKFiscal.GetTestCertPassword());
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionFinish.Invoke();

        // [THEN] The corrected password is saved
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), DKFiscalizationSetup."Signing Certificate Password", 'Finishing the wizard must save the corrected password.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardFinishSavesTheValuesTypedInTheWizard()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: finishing the DK wizard saves what was typed on its steps.
        Initialize();

        // [GIVEN] A signing certificate, with fiscalization disabled and no SAF-T sender or contact saved
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Enable DK Fiscal" := false;
        DKFiscalizationSetup."SAF-T Audit File Sender" := '';
        DKFiscalizationSetup."SAF-T Contact No." := '';
        DKFiscalizationSetup.Modify();

        // [WHEN] Fiscalization is enabled and the SAF-T sender and contact are typed in the wizard, and the wizard is finished
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.DKEnableFiscalPage."Enable DK Fiscal".SetValue(true);
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.DKSAFTSetupPage."SAF-T Audit File Sender".SetValue(CreateWizardVendorNo());
        Wizard.DKSAFTSetupPage."SAF-T Contact No.".SetValue(CreateWizardEmployeeNo());
        Wizard.ActionNext.Invoke();
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled when every step is filled in.');
        Wizard.ActionFinish.Invoke();

        // [THEN] The typed values are saved, and the certificate is kept
        DKFiscalizationSetup.Get();
        _Assert.IsTrue(DKFiscalizationSetup."Enable DK Fiscal", 'Finishing the wizard must save Enable DK Fiscal.');
        _Assert.AreEqual(CreateWizardVendorNo(), DKFiscalizationSetup."SAF-T Audit File Sender", 'Finishing the wizard must save the SAF-T sender.');
        _Assert.AreEqual(CreateWizardEmployeeNo(), DKFiscalizationSetup."SAF-T Contact No.", 'Finishing the wizard must save the SAF-T contact.');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'Finishing the wizard must keep the signing certificate.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WizardKeepsTheTypedSAFTValuesAfterGoingBack()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        Wizard: TestPage "NPR Setup DK Fiscal";
    begin
        // [SCENARIO] COM-2000 review: going back in the DK wizard does not reset the values typed on its steps to the saved setup.
        Initialize();

        // [GIVEN] Fiscalization enabled with a signing certificate, and no SAF-T sender or contact saved
        CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."SAF-T Audit File Sender" := '';
        DKFiscalizationSetup."SAF-T Contact No." := '';
        DKFiscalizationSetup.Modify();

        // [WHEN] The SAF-T sender and contact are typed, the user goes back to the certificate step and forward to the last step, and finishes
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.DKSAFTSetupPage."SAF-T Audit File Sender".SetValue(CreateWizardVendorNo());
        Wizard.DKSAFTSetupPage."SAF-T Contact No.".SetValue(CreateWizardEmployeeNo());
        Wizard.ActionBack.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled when every step is filled in.');
        Wizard.ActionFinish.Invoke();

        // [THEN] The typed values are saved
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(CreateWizardVendorNo(), DKFiscalizationSetup."SAF-T Audit File Sender", 'The typed SAF-T sender must survive going back.');
        _Assert.AreEqual(CreateWizardEmployeeNo(), DKFiscalizationSetup."SAF-T Contact No.", 'The typed SAF-T contact must survive going back.');
    end;

    local procedure FormatValidatorTotal(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; POSUnitNo: Code[10]; ReportXPath: Text): Text
    var
        Nodes: XmlNodeList;
        Node: XmlNode;
        TransactionNode: XmlNode;
        Amount: Decimal;
        ReturnAmount: Decimal;
        Total: Decimal;
        PredefinedBasicID: Text;
    begin
        // Mirrors EventReport and CashTrans in SKAT's ufst-xml-validation v1.0.9 (validate_value_test.py).
        Document.SelectNodes(CashRegisterXPath(POSUnitNo) + '/s:cashtransaction', NamespaceManager, Nodes);
        foreach TransactionNode in Nodes do begin
            TransactionNode.SelectSingleNode('s:transType', NamespaceManager, Node);
            PredefinedBasicID := SelectText(
                Document, NamespaceManager, StrSubstNo('/s:auditfile/s:company/s:basics/s:basic[s:basicID=''%1'']/s:predefinedBasicID', Node.AsXmlElement().InnerText()));
            if PredefinedBasicID in ['11001', '11002', '11004', '11005', '11006', '11009', '11012', '11013', '11015', '11016', '11017'] then begin
                TransactionNode.SelectSingleNode('s:transAmntIn', NamespaceManager, Node);
                Evaluate(Amount, Node.AsXmlElement().InnerText(), 9);
                TransactionNode.SelectSingleNode('s:amntTp', NamespaceManager, Node);
                if Node.AsXmlElement().InnerText() = 'D' then
                    Total -= Abs(Amount)
                else
                    Total += Abs(Amount);
            end;
        end;
        Evaluate(ReturnAmount, SelectText(Document, NamespaceManager, ReportXPath + '/s:reportReturnAmnt'), 9);
        exit(Format(Total + Abs(ReturnAmount), 0, 9));
    end;

    local procedure UpdateEntryItemTotals(var POSEntry: Record "NPR POS Entry")
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        // As POS Entry Management RecalculatePOSEntry stores them when a sale ends.
        POSEntry.Get(POSEntry."Entry No.");
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Item);
        POSEntrySalesLine.SetFilter(Quantity, '>0');
        POSEntrySalesLine.CalcSums("Amount Incl. VAT (LCY)");
        POSEntry."Item Sales (LCY)" := POSEntrySalesLine."Amount Incl. VAT (LCY)";
        POSEntrySalesLine.SetFilter(Quantity, '<0');
        POSEntrySalesLine.CalcSums("Amount Incl. VAT (LCY)");
        POSEntry."Item Returns (LCY)" := POSEntrySalesLine."Amount Incl. VAT (LCY)";
        POSEntry.Modify();
    end;

    local procedure CreateTwoZReportsWithSales(var POSUnit: Record "NPR POS Unit"; var CashPaymentMethod: Record "NPR POS Payment Method"; var ItemCategoryCode: Code[20])
    var
        POSStore: Record "NPR POS Store";
        POSAuditLog: Record "NPR POS Audit Log";
        Salesperson: Record "Salesperson/Purchaser";
        EarlierPOSEntry: Record "NPR POS Entry";
        POSEntry: Record "NPR POS Entry";
        CancelledPOSEntry: Record "NPR POS Entry";
        EFTPaymentMethod: Record "NPR POS Payment Method";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        FirstZReport: Record "NPR POS Workshift Checkpoint";
        SecondZReport: Record "NPR POS Workshift Checkpoint";
        FiscalNoPrefix: Code[10];
    begin
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreatePaymentMethod(CashPaymentMethod, Enum::"NPR Payment Processing Type"::CASH);
        _LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        ItemCategoryCode := CopyStr(_LibraryUtility.GenerateRandomCode20(POSEntrySalesLine.FieldNo("Item Category Code"), Database::"NPR POS Entry Sales Line"), 1, MaxStrLen(ItemCategoryCode));
        FiscalNoPrefix := CopyStr(POSUnit."No.", 1, MaxStrLen(FiscalNoPrefix));

        // Before the first Z report: a sale, a drawer opening and a receipt copy, none of which belong to the second Z report
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, FiscalNoPrefix + '-1', 999);
        FindFiscalEntry(EarlierPOSEntry, FiscalNoPrefix + '-1');
        AddItemLine(EarlierPOSEntry, 10000, CreateItemNo(), 1, 999, 799.2);
        AddPaymentLine(EarlierPOSEntry, 10000, CashPaymentMethod.Code, 999);
        UpdateEntryItemTotals(EarlierPOSEntry);
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::MANUAL_DRAWER_OPEN, 0, '', CreateDateTime(_TestDate, 090000T));
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::RECEIPT_COPY, EarlierPOSEntry."Entry No.", EarlierPOSEntry."Fiscal No.", CreateDateTime(_TestDate, 093000T));
        CreateZReport(POSUnit, CreateDateTime(_TestDate, 100000T), FirstZReport);

        // Between the Z reports: 2 items sold and 1 returned, paid 200 in cash, and a cancelled sale of 30.
        // Both lines have a discount of 3.33 excl. VAT, which a customer without Prices Including VAT stores incl. VAT as 4.1625 (POSCreateEntry).
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, FiscalNoPrefix + '-2', 200);
        FindFiscalEntry(POSEntry, FiscalNoPrefix + '-2');
        POSEntry."Salesperson Code" := Salesperson.Code;
        POSEntry.Modify();
        AddItemLine(POSEntry, 10000, CreateItemNo(), 2, 250, 200);
        AddItemLine(POSEntry, 20000, CreateItemNo(), -1, -50, -40);
        POSEntrySalesLine.Get(POSEntry."Entry No.", 10000);
        POSEntrySalesLine."Item Category Code" := ItemCategoryCode;
        POSEntrySalesLine."Line Discount Amount Incl. VAT" := 4.1625;
        POSEntrySalesLine.Modify();
        POSEntrySalesLine.Get(POSEntry."Entry No.", 20000);
        POSEntrySalesLine."Item Category Code" := ItemCategoryCode;
        POSEntrySalesLine."Line Discount Amount Incl. VAT" := 4.1625;
        POSEntrySalesLine.Modify();
        AddPaymentLine(POSEntry, 10000, CashPaymentMethod.Code, 200);
        UpdateEntryItemTotals(POSEntry);

        // A copy of a sales order line, as POSCreateEntry adds them when a deposit is paid with Post with Job Queue on. It is not part of this sale.
        AddItemLine(POSEntry, 30000, CreateItemNo(), 1, 1000, 800);
        POSEntrySalesLine.Get(POSEntry."Entry No.", 30000);
        POSEntrySalesLine."Item Category Code" := ItemCategoryCode;
        POSEntrySalesLine."Line Discount Amount Incl. VAT" := 5;
        POSEntrySalesLine."Exclude from Posting" := true;
        POSEntrySalesLine.Modify();

        // Cancel Sale deletes the lines before it ends the sale, so the cancelled entry has no amount. The DK audit handler logs the cancelled amount.
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, FiscalNoPrefix + '-3', 0);
        FindFiscalEntry(CancelledPOSEntry, FiscalNoPrefix + '-3');
        CancelledPOSEntry."Entry Type" := CancelledPOSEntry."Entry Type"::"Cancelled Sale";
        CancelledPOSEntry.Modify();
        InsertCancelledSaleLog(CancelledPOSEntry, '30', CreateDateTime(_TestDate, 110000T));

        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::MANUAL_DRAWER_OPEN, 0, '', CreateDateTime(_TestDate, 120000T));
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::AUTO_DRAWER_OPEN, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 130000T));
        InsertAuditLog(POSUnit."No.", POSAuditLog."Action Type"::RECEIPT_COPY, POSEntry."Entry No.", POSEntry."Fiscal No.", CreateDateTime(_TestDate, 140000T));

        CreateZReport(POSUnit, CreateDateTime(_TestDate, 180000T), SecondZReport);

        // End of day stores the opening float on the Z report's payment bin checkpoints, never on the Z report itself.
        // Only the local currency cash counts: the foreign currency cash and the EFT bin must be left out.
        CreatePaymentMethod(EFTPaymentMethod, Enum::"NPR Payment Processing Type"::EFT);
        CreateBinCheckpoint(SecondZReport, CashPaymentMethod.Code, '', 500);
        CreateBinCheckpoint(SecondZReport, CashPaymentMethod.Code, 'EUR', 100);
        CreateBinCheckpoint(SecondZReport, EFTPaymentMethod.Code, '', 70);
    end;

    local procedure CreateBinCheckpoint(ZReport: Record "NPR POS Workshift Checkpoint"; PaymentMethodCode: Code[10]; CurrencyCode: Code[10]; FloatAmount: Decimal)
    var
        PaymentBinCheckpoint: Record "NPR POS Payment Bin Checkp.";
    begin
        PaymentBinCheckpoint.Init();
        PaymentBinCheckpoint."Workshift Checkpoint Entry No." := ZReport."Entry No.";
        PaymentBinCheckpoint."Payment Method No." := PaymentMethodCode;
        PaymentBinCheckpoint."Payment Type No." := PaymentMethodCode;
        PaymentBinCheckpoint."Currency Code" := CurrencyCode;
        PaymentBinCheckpoint."Float Amount" := FloatAmount;
        PaymentBinCheckpoint.Insert();
    end;

    local procedure CreateZReport(POSUnit: Record "NPR POS Unit"; CreatedAt: DateTime; var ZReport: Record "NPR POS Workshift Checkpoint")
    var
        BalancingPOSEntry: Record "NPR POS Entry";
    begin
        // No library helper takes a Z report without running the end-of-day POS workflow.
        BalancingPOSEntry.Init();
        BalancingPOSEntry."POS Store Code" := POSUnit."POS Store Code";
        BalancingPOSEntry."POS Unit No." := POSUnit."No.";
        BalancingPOSEntry."Entry Type" := BalancingPOSEntry."Entry Type"::Balancing;
        BalancingPOSEntry."Entry Date" := DT2Date(CreatedAt);
        BalancingPOSEntry."Starting Time" := DT2Time(CreatedAt);
        BalancingPOSEntry.Insert();

        Clear(ZReport);
        ZReport.Init();
        ZReport."POS Unit No." := POSUnit."No.";
        ZReport.Type := ZReport.Type::ZREPORT;
        ZReport.Open := false;
        ZReport."Created At" := CreatedAt;
        ZReport."POS Entry No." := BalancingPOSEntry."Entry No.";
        ZReport.Insert();
    end;

    local procedure InsertAuditLog(POSUnitNo: Code[10]; ActionType: Option; POSEntryNo: Integer; FiscalNo: Code[20]; LogTimestamp: DateTime)
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // Inserted directly, because the audit log manager only logs on units with an enabled audit profile.
        POSAuditLog.Init();
        POSAuditLog."Action Type" := ActionType;
        POSAuditLog."Acted on POS Unit No." := POSUnitNo;
        POSAuditLog."Active POS Unit No." := POSUnitNo;
        POSAuditLog."Acted on POS Entry No." := POSEntryNo;
        POSAuditLog."Acted on POS Entry Fiscal No." := FiscalNo;
        POSAuditLog."Log Timestamp" := LogTimestamp;
        POSAuditLog.Insert();
    end;

    local procedure InsertAuditLogWithInfo(POSUnitNo: Code[10]; ActionType: Option; AdditionalInformation: Text[250]; LogTimestamp: DateTime)
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        InsertAuditLog(POSUnitNo, ActionType, 0, '', LogTimestamp);
        POSAuditLog.SetRange("Acted on POS Unit No.", POSUnitNo);
        POSAuditLog.FindLast();
        POSAuditLog."Additional Information" := AdditionalInformation;
        POSAuditLog.Modify();
    end;

    local procedure CreateCancelledSale(POSUnit: Record "NPR POS Unit"; CancelledAmount: Text[250]; LogTimestamp: DateTime)
    var
        CancelledPOSEntry: Record "NPR POS Entry";
    begin
        CancelledPOSEntry.Init();
        CancelledPOSEntry."POS Store Code" := POSUnit."POS Store Code";
        CancelledPOSEntry."POS Unit No." := POSUnit."No.";
        CancelledPOSEntry."Entry Type" := CancelledPOSEntry."Entry Type"::"Cancelled Sale";
        CancelledPOSEntry."Entry Date" := DT2Date(LogTimestamp);
        CancelledPOSEntry."Starting Time" := DT2Time(LogTimestamp);
        CancelledPOSEntry.Insert();
        InsertCancelledSaleLog(CancelledPOSEntry, CancelledAmount, LogTimestamp);
    end;

    local procedure InsertCancelledSaleLog(CancelledPOSEntry: Record "NPR POS Entry"; CancelledAmount: Text[250]; LogTimestamp: DateTime)
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // As the DK audit handler logs Cancel Sale: on the POS sale, which the cancelled POS entry keeps the SystemId of, with the cancelled amount.
        InsertAuditLogWithInfo(CancelledPOSEntry."POS Unit No.", POSAuditLog."Action Type"::CANCEL_POS_SALE_LINE, CancelledAmount, LogTimestamp);
        POSAuditLog.SetRange("Acted on POS Unit No.", CancelledPOSEntry."POS Unit No.");
        POSAuditLog.FindLast();
        POSAuditLog."Active POS Sale SystemId" := CancelledPOSEntry.SystemId;
        POSAuditLog.Modify();
    end;

    local procedure CashRegisterXPath(POSUnitNo: Code[10]): Text
    begin
        exit(StrSubstNo('//s:cashregister[s:registerID=''%1'']', POSUnitNo));
    end;

    local procedure FindFiscalEntry(var POSEntry: Record "NPR POS Entry"; FiscalNo: Code[20])
    begin
        POSEntry.SetRange("Fiscal No.", FiscalNo);
        POSEntry.FindLast();
        POSEntry."Document No." := FiscalNo;
        POSEntry.Modify();
    end;

    local procedure CreateEFTTransaction(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; POSEntry: Record "NPR POS Entry"; SalesLineNo: Integer)
    begin
        EFTTransactionRequest.Init();
        EFTTransactionRequest."Sales Ticket No." := POSEntry."Document No.";
        EFTTransactionRequest."Register No." := POSEntry."POS Unit No.";
        EFTTransactionRequest."Sales Line No." := SalesLineNo;
        EFTTransactionRequest.Successful := true;
        EFTTransactionRequest.Insert(true);
    end;

    local procedure CreateFiscalSale(var POSEntry: Record "NPR POS Entry"; FiscalNo: Code[20]; SalespersonCode: Code[20]; AmountInclTax: Decimal)
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        CreateFiscalPOSEntry(POSStore.Code, POSUnit."No.", _TestDate, FiscalNo, AmountInclTax);
        POSEntry.SetRange("Fiscal No.", FiscalNo);
        POSEntry.FindLast();
        POSEntry."Document No." := FiscalNo;
        POSEntry."Salesperson Code" := SalespersonCode;
        POSEntry.Modify();
    end;

    local procedure CreateSignedFiscalSale(POSUnit: Record "NPR POS Unit"; var POSEntry: Record "NPR POS Entry"; FiscalNo: Code[20])
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        CreateSignedFiscalSale(POSUnit, POSEntry, FiscalNo, POSAuditLog."Action Type"::DIRECT_SALE_END);
    end;

    local procedure CreateSignedFiscalSale(POSUnit: Record "NPR POS Unit"; var POSEntry: Record "NPR POS Entry"; FiscalNo: Code[20]; SaleEndActionType: Option)
    begin
        CreateSignedFiscalSale(POSUnit, POSEntry, FiscalNo, SaleEndActionType, 120000T);
    end;

    local procedure CreateSignedFiscalSale(POSUnit: Record "NPR POS Unit"; var POSEntry: Record "NPR POS Entry"; FiscalNo: Code[20]; SaleEndActionType: Option; StartingTime: Time)
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSAuditLogMgt: Codeunit "NPR POS Audit Log Mgt.";
        POSSession: Codeunit "NPR POS Session";
    begin
        // An earlier POS test codeunit can leave its POS session open, and the audit log would then read that session's sale.
        POSSession.ClearAll();
        Clear(POSSession);

        CreateFiscalPOSEntry(POSUnit."POS Store Code", POSUnit."No.", _TestDate, FiscalNo, 125);
        POSEntry.SetRange("Fiscal No.", FiscalNo);
        POSEntry.FindLast();
        POSEntry."Document No." := FiscalNo;
        POSEntry."Starting Time" := StartingTime;
        POSEntry."Post Item Entry Status" := POSEntry."Post Item Entry Status"::"Not To Be Posted";
        if SaleEndActionType = POSAuditLog."Action Type"::CREDIT_SALE_END then
            POSEntry."Entry Type" := POSEntry."Entry Type"::"Credit Sale";
        POSEntry.Modify();

        POSAuditLogMgt.CreateEntryExtended(POSEntry.RecordId(), SaleEndActionType, POSEntry."Entry No.", POSEntry."Fiscal No.", POSUnit."No.", '', '');
    end;

    local procedure VerifyExportedDateAndTimeAreSigned(FiscalNo: Code[20]; SaleEndActionType: Option; StartingTime: Time; ExpectedTime: Text)
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        InStr: InStream;
        SignedValue: Text;
        NamespaceManager: XmlNamespaceManager;
        Document: XmlDocument;
    begin
        Initialize();

        // [GIVEN] DK fiscalization and a signed sale that started at the given time
        CreateDKAuditSetup(POSUnit);
        CreateSignedFiscalSale(POSUnit, POSEntry, FiscalNo, SaleEndActionType, StartingTime);

        // [WHEN] The SAF-T file is exported
        RunExport(Document, NamespaceManager);

        // [THEN] transTime is the start of the sale as hh:mm:ss
        _Assert.AreEqual(ExpectedTime, SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transTime'), 'transTime must be the time of the sale in whole seconds.');

        // [THEN] The signed date and time are exactly transDate and transTime
        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetRange("Action Type", SaleEndActionType);
        POSAuditLog.SetAutoCalcFields("Signature Base Value");
        POSAuditLog.FindFirst();
        POSAuditLog."Signature Base Value".CreateInStream(InStr, TextEncoding::UTF8);
        InStr.ReadText(SignedValue);
        _Assert.AreEqual(
            SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transDate') + ';' + SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:transTime'),
            SignedValue.Split(';').Get(2) + ';' + SignedValue.Split(';').Get(3),
            'The signed date and time must be the exported transDate and transTime.');

        AssertAllConfirmsRaised();
    end;

    local procedure ReadSignature(POSAuditLog: Record "NPR POS Audit Log") Signature: Text
    var
        InStr: InStream;
        Chunk: Text;
    begin
        POSAuditLog.CalcFields("Electronic Signature");
        POSAuditLog."Electronic Signature".CreateInStream(InStr, TextEncoding::UTF8);
        while not InStr.EOS() do begin
            InStr.ReadText(Chunk);
            Signature += Chunk;
        end;
    end;

    local procedure AddItemLine(POSEntry: Record "NPR POS Entry"; LineNo: Integer; ItemNo: Code[20]; Qty: Decimal; AmountInclVAT: Decimal; AmountExclVAT: Decimal)
    var
        SalesLine: Record "NPR POS Entry Sales Line";
    begin
        AddSalesLine(POSEntry, LineNo, SalesLine.Type::Item, ItemNo, Qty, AmountInclVAT, AmountExclVAT, 'Test item');
    end;

    local procedure AddSalesLine(POSEntry: Record "NPR POS Entry"; LineNo: Integer; LineType: Option Comment,"G/L Account",Item,Customer,Voucher,Payout,Rounding; No: Code[20]; Qty: Decimal; AmountInclVAT: Decimal; AmountExclVAT: Decimal; LineDescription: Text[100])
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        POSEntrySalesLine.Init();
        POSEntrySalesLine."POS Entry No." := POSEntry."Entry No.";
        POSEntrySalesLine."Line No." := LineNo;
        POSEntrySalesLine."POS Store Code" := POSEntry."POS Store Code";
        POSEntrySalesLine."POS Unit No." := POSEntry."POS Unit No.";
        POSEntrySalesLine."Document No." := POSEntry."Document No.";
        POSEntrySalesLine.Type := LineType;
        POSEntrySalesLine."No." := No;
        POSEntrySalesLine.Description := LineDescription;
        POSEntrySalesLine.Quantity := Qty;
        POSEntrySalesLine."Amount Incl. VAT (LCY)" := AmountInclVAT;
        POSEntrySalesLine."Amount Excl. VAT (LCY)" := AmountExclVAT;
        POSEntrySalesLine."Amount Incl. VAT" := AmountInclVAT;
        POSEntrySalesLine."Amount Excl. VAT" := AmountExclVAT;
        if AmountExclVAT <> 0 then
            POSEntrySalesLine."VAT %" := Round((AmountInclVAT - AmountExclVAT) / AmountExclVAT * 100, 0.01);
        POSEntrySalesLine."VAT Base Amount" := AmountExclVAT;
        POSEntrySalesLine.Insert();
    end;

    local procedure AddPaymentLine(POSEntry: Record "NPR POS Entry"; LineNo: Integer; POSPaymentMethodCode: Code[10]; AmountLCY: Decimal)
    var
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
    begin
        POSEntryPaymentLine.Init();
        POSEntryPaymentLine."POS Entry No." := POSEntry."Entry No.";
        POSEntryPaymentLine."Line No." := LineNo;
        POSEntryPaymentLine."POS Store Code" := POSEntry."POS Store Code";
        POSEntryPaymentLine."POS Unit No." := POSEntry."POS Unit No.";
        POSEntryPaymentLine."Document No." := POSEntry."Document No.";
        POSEntryPaymentLine."POS Payment Method Code" := POSPaymentMethodCode;
        POSEntryPaymentLine.Amount := AmountLCY;
        POSEntryPaymentLine."Amount (LCY)" := AmountLCY;
        POSEntryPaymentLine."Payment Amount" := AmountLCY;
        POSEntryPaymentLine.Insert();
    end;

    local procedure CreateVATPostingSetup(var VATPostingSetup: Record "VAT Posting Setup"; VATPct: Decimal)
    var
        VATBusinessPostingGroup: Record "VAT Business Posting Group";
        VATProductPostingGroup: Record "VAT Product Posting Group";
    begin
        _LibraryERM.CreateVATBusinessPostingGroup(VATBusinessPostingGroup);
        _LibraryERM.CreateVATProductPostingGroup(VATProductPostingGroup);
        _LibraryERM.CreateVATPostingSetup(VATPostingSetup, VATBusinessPostingGroup.Code, VATProductPostingGroup.Code);
        // Its own code, so the tests tell the exported VAT identifier apart from the VAT product posting group.
        VATPostingSetup."VAT Identifier" := _LibraryUtility.GenerateRandomCode(VATPostingSetup.FieldNo("VAT Identifier"), Database::"VAT Posting Setup");
        VATPostingSetup."VAT %" := VATPct;
        VATPostingSetup.Description := CopyStr('DK SAF-T test VAT ' + Format(VATPct), 1, MaxStrLen(VATPostingSetup.Description));
        VATPostingSetup.Modify();
    end;

    local procedure SetLineVAT(POSEntry: Record "NPR POS Entry"; LineNo: Integer; VATPostingSetup: Record "VAT Posting Setup")
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        POSEntrySalesLine.Get(POSEntry."Entry No.", LineNo);
        POSEntrySalesLine."VAT Bus. Posting Group" := VATPostingSetup."VAT Bus. Posting Group";
        POSEntrySalesLine."VAT Prod. Posting Group" := VATPostingSetup."VAT Prod. Posting Group";
        POSEntrySalesLine."VAT Identifier" := VATPostingSetup."VAT Identifier";
        POSEntrySalesLine."VAT %" := VATPostingSetup."VAT %";
        POSEntrySalesLine.Modify();
    end;

    local procedure VatCodeDetailXPath(VATCode: Code[20]): Text
    begin
        exit(StrSubstNo('/s:auditfile/s:company/s:vatCodeDetails/s:vatCodeDetail[s:vatCode=''%1'']', VATCode));
    end;

    local procedure CreatePaymentMethod(var POSPaymentMethod: Record "NPR POS Payment Method"; ProcessingType: Enum "NPR Payment Processing Type")
    begin
        _LibraryPOSMasterData.CreatePOSPaymentMethod(POSPaymentMethod, '', ProcessingType);
        POSPaymentMethod."Processing Type" := ProcessingType;
        POSPaymentMethod.Modify();
    end;

    local procedure CreateItemNo(): Code[20]
    var
        Item: Record Item;
    begin
        _LibraryInventory.CreateItem(Item);
        exit(Item."No.");
    end;

    local procedure RunExport(var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager)
    begin
        RunExportForPeriod(_TestDate, _TestDate, Document, NamespaceManager);
    end;

    local procedure RunExportForPeriod(StartingDate: Date; EndingDate: Date; var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager)
    var
        SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header";
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        CreateExportHeader(SAFTExportHeader, StartingDate, EndingDate, false);
        EnqueueConfirm(_GenerateImmediatelyQstTxt, true);
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        SAFTExportLine.FindFirst();
        _Assert.AreEqual(SAFTExportLine.Status::Completed, SAFTExportLine.Status, 'The export line must complete.');
        ReadExportedXml(SAFTExportLine, Document, NamespaceManager);
    end;

    local procedure TransactionXPathFor(POSEntry: Record "NPR POS Entry"): Text
    begin
        exit(StrSubstNo('//s:cashtransaction[s:transID=''%1'']', POSEntry."Fiscal No."));
    end;

    local procedure OpenDKWizardOnCertificateStep(var Wizard: TestPage "NPR Setup DK Fiscal")
    begin
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
    end;

    local procedure CreateWizardVendorNo(): Code[20]
    var
        Vendor: Record Vendor;
    begin
        Vendor."No." := 'DKWIZVENDOR';
        if not Vendor.Find() then
            Vendor.Insert();
        exit(Vendor."No.");
    end;

    local procedure CreateWizardEmployeeNo(): Code[20]
    var
        Employee: Record Employee;
    begin
        Employee."No." := 'DKWIZEMPLOYEE';
        if not Employee.Find() then
            Employee.Insert();
        exit(Employee."No.");
    end;

    local procedure SetSAFTSenderAndContact()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
    begin
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."SAF-T Audit File Sender" := 'DKSAFTSENDER';
        DKFiscalizationSetup."SAF-T Contact No." := 'DKSAFTCONTACT';
        DKFiscalizationSetup.Modify();
    end;

    local procedure PEMCertificate(PublicDER: Text): Text
    begin
        exit('-----BEGIN CERTIFICATE-----' + PublicDER + '-----END CERTIFICATE-----');
    end;

    local procedure CertificateDataWithoutLineBreaks(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; POSEntry: Record "NPR POS Entry"): Text
    var
        CR: Char;
        LF: Char;
    begin
        CR := 13;
        LF := 10;
        exit(DelChr(SelectText(Document, NamespaceManager, TransactionXPathFor(POSEntry) + '/s:certificateData'), '=', Format(CR) + Format(LF)));
    end;

    local procedure SelectText(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; XPath: Text): Text
    var
        Node: XmlNode;
    begin
        _Assert.IsTrue(Document.SelectSingleNode(XPath, NamespaceManager, Node), StrSubstNo('No element matches %1.', XPath));
        exit(Node.AsXmlElement().InnerText());
    end;

    local procedure ChildNames(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; XPath: Text) Names: Text
    var
        Node: XmlNode;
        Child: XmlNode;
        PreviousName: Text;
    begin
        // Repeated elements (several ctLine or payment) are listed once, since only the order between different elements matters.
        _Assert.IsTrue(Document.SelectSingleNode(XPath, NamespaceManager, Node), StrSubstNo('No element matches %1.', XPath));
        foreach Child in Node.AsXmlElement().GetChildElements() do
            if Child.AsXmlElement().LocalName() <> PreviousName then begin
                PreviousName := Child.AsXmlElement().LocalName();
                if Names <> '' then
                    Names += ',';
                Names += PreviousName;
            end;
    end;

    local procedure AssertBasic(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; BasicID: Text; ExpectedBasicType: Text; ExpectedPredefinedBasicID: Text)
    var
        BasicXPath: Text;
    begin
        _Assert.AreNotEqual('', BasicID, 'The code that must be declared in basics is empty.');
        BasicXPath := StrSubstNo('/s:auditfile/s:company/s:basics/s:basic[s:basicID=''%1'']', BasicID);
        _Assert.AreEqual(1, CountNodes(Document, NamespaceManager, BasicXPath), StrSubstNo('Code ''%1'' must be declared once in basics.', BasicID));
        _Assert.AreEqual(ExpectedBasicType, SelectText(Document, NamespaceManager, BasicXPath + '/s:basicType'), StrSubstNo('Wrong basicType for code ''%1''.', BasicID));
        if ExpectedPredefinedBasicID <> '' then
            _Assert.AreEqual(
                ExpectedPredefinedBasicID, SelectText(Document, NamespaceManager, BasicXPath + '/s:predefinedBasicID'),
                StrSubstNo('Wrong predefinedBasicID for code ''%1''.', BasicID));
        _Assert.AreNotEqual('', SelectText(Document, NamespaceManager, BasicXPath + '/s:basicDesc'), StrSubstNo('Code ''%1'' must have a basicDesc.', BasicID));
    end;

    local procedure Initialize()
    begin
        Clear(_ExpectedConfirmQuestions);
        Clear(_ConfirmReplies);
        EnsureDKFiscalizationSetup();
        // The export check and the export read every POS unit, so each test works on a day of its own, away from the other tests' data.
        // The days are 20 days apart, so a test can also use the days just before its own.
        if _BaseDate = 0D then
            _BaseDate := WorkDate();
        _TestDateNo += 1;
        _TestDate := CalcDate(StrSubstNo('<-%1D>', 1000 + 20 * _TestDateNo), _BaseDate);
    end;

    local procedure EnsureDKFiscalizationSetup()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
    begin
        if not DKFiscalizationSetup.Get() then begin
            DKFiscalizationSetup.Init();
            DKFiscalizationSetup.Insert();
        end;
        DKFiscalizationSetup."SAF-T Contact No." := 'DKSAFTTEST';
        DKFiscalizationSetup."SAF-T Audit File Sender" := '';
        DKFiscalizationSetup.Modify();
    end;

    local procedure EnqueueConfirm(ExpectedQuestion: Text; Reply: Boolean)
    begin
        _ExpectedConfirmQuestions.Add(ExpectedQuestion);
        _ConfirmReplies.Add(Reply);
    end;

    local procedure AssertAllConfirmsRaised()
    begin
        _Assert.AreEqual(0, _ExpectedConfirmQuestions.Count(), 'Not every expected confirmation was raised.');
    end;

    local procedure CreateExportHeader(var SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; StartingDate: Date; EndingDate: Date; RunInBackground: Boolean)
    begin
        SAFTExportHeader.Init();
        SAFTExportHeader.Insert(true);
        SAFTExportHeader."Starting Date" := StartingDate;
        SAFTExportHeader."Ending Date" := EndingDate;
        SAFTExportHeader."Parallel Processing" := RunInBackground;
        SAFTExportHeader.Modify();
    end;

    local procedure CreateExportInProgress(var SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; var SAFTExportLine: Record "NPR DK SAF-T Cash Export Line")
    begin
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, true);
        SAFTExportHeader."Earliest Start Date/Time" := CreateDateTime(Today() + 30, 0T);
        SAFTExportHeader.Modify();
        Codeunit.Run(Codeunit::"NPR DK SAF-T Cash Export Mgt.", SAFTExportHeader);

        SAFTExportHeader.Find();
        SAFTExportHeader.TestField(Status, SAFTExportHeader.Status::"In Progress");
        SAFTExportLine.Get(SAFTExportHeader.ID, 1);
        _Assert.IsTrue(TaskScheduler.TaskExists(SAFTExportLine."Task ID"), 'A task must be scheduled for the export line.');
    end;

    local procedure CreateLegacySplitExport(var SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; NoOfLines: Integer)
    var
        LineNo: Integer;
    begin
        CreateExportHeader(SAFTExportHeader, _TestDate, _TestDate, false);
        for LineNo := 1 to NoOfLines do
            InsertLegacyLine(SAFTExportHeader, LineNo, LineNo = 1);
        SAFTExportHeader.Status := SAFTExportHeader.Status::Completed;
        SAFTExportHeader.Modify();
    end;

    local procedure InsertLegacyLine(SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; LineNo: Integer; MasterData: Boolean)
    var
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
        OutStr: OutStream;
    begin
        SAFTExportLine.Init();
        SAFTExportLine.ID := SAFTExportHeader.ID;
        SAFTExportLine."Line No." := LineNo;
        SAFTExportLine.Status := SAFTExportLine.Status::Completed;
#pragma warning disable AL0432
        SAFTExportLine."Master Data" := MasterData;
#pragma warning restore AL0432
        SAFTExportLine."Starting Date" := SAFTExportHeader."Starting Date";
        SAFTExportLine."Ending Date" := SAFTExportHeader."Ending Date";
        SAFTExportLine."SAF-T File".CreateOutStream(OutStr, TextEncoding::UTF8);
        OutStr.WriteText('<auditfile/>');
        SAFTExportLine.Insert();
    end;

    local procedure CreatePOSStoreAndUnit(var POSStore: Record "NPR POS Store"; var POSUnit: Record "NPR POS Unit")
    var
        POSSetup: Record "NPR POS Setup";
    begin
        // Insert minimal store/unit records directly to avoid LibraryPOSMasterData's Cartesian
        // store x payment-method posting setup (bank accounts, customers, G/L accounts, and
        // contacts that accumulate across tests under codeunit test isolation).
        _LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        POSStore.Init();
        POSStore.Code := CopyStr(
            _LibraryUtility.GenerateRandomCode(POSStore.FieldNo(Code), Database::"NPR POS Store"),
            1, MaxStrLen(POSStore.Code));
        POSStore.Insert(true);
        CreatePOSUnitInStore(POSStore, POSUnit);
    end;

    local procedure CreatePOSUnitInStore(POSStore: Record "NPR POS Store"; var POSUnit: Record "NPR POS Unit")
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        // Give every unit its own bare audit profile (blank handler) so non-DK tests still
        // exercise the handler check in DKAuditMgt.IsDKAuditEnabled, matching production units.
        POSAuditProfile.Init();
        POSAuditProfile.Code := CopyStr(
            _LibraryUtility.GenerateRandomCode(POSAuditProfile.FieldNo(Code), Database::"NPR POS Audit Profile"),
            1, MaxStrLen(POSAuditProfile.Code));
        POSAuditProfile.Insert(true);

        POSUnit.Init();
        POSUnit."No." := CopyStr(
            _LibraryUtility.GenerateRandomCode(POSUnit.FieldNo("No."), Database::"NPR POS Unit"),
            1, MaxStrLen(POSUnit."No."));
        POSUnit."POS Store Code" := POSStore.Code;
        POSUnit."POS Audit Profile" := POSAuditProfile.Code;
        POSUnit.Insert(true);
    end;

    local procedure CreateDKAuditSetup(var POSUnit: Record "NPR POS Unit")
    var
        POSStore: Record "NPR POS Store";
    begin
        CreatePOSStoreAndUnit(POSStore, POSUnit);
        _LibraryDKFiscal.EnableDKAudit(POSUnit);
    end;

    local procedure CreateFiscalPOSEntry(POSStoreCode: Code[10]; POSUnitNo: Code[10]; EntryDate: Date; FiscalNo: Code[20]; AmountInclTax: Decimal)
    var
        POSEntry: Record "NPR POS Entry";
    begin
        // No library helper creates a finished fiscal POS entry without running a full POS sale.
        POSEntry.Init();
        POSEntry."POS Store Code" := POSStoreCode;
        POSEntry."POS Unit No." := POSUnitNo;
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Direct Sale";
        POSEntry."Entry Date" := EntryDate;
        POSEntry."Starting Time" := 120000T;
        POSEntry."Fiscal No." := FiscalNo;
        POSEntry."Amount Incl. Tax" := AmountInclTax;
        POSEntry."Amount Excl. Tax" := Round(AmountInclTax / 1.25);
        POSEntry.Insert();
    end;

    local procedure VerifySingleGeneratedFile(SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; CountErrorMsg: Text)
    var
        SAFTExportLine: Record "NPR DK SAF-T Cash Export Line";
    begin
        SAFTExportLine.SetRange(ID, SAFTExportHeader.ID);
        _Assert.AreEqual(1, SAFTExportLine.Count(), CountErrorMsg);
        SAFTExportLine.SetAutoCalcFields("SAF-T File");
        SAFTExportLine.FindFirst();
        _Assert.AreEqual(SAFTExportLine.Status::Completed, SAFTExportLine.Status, 'The regenerated line must complete.');
        _Assert.IsTrue(SAFTExportLine."SAF-T File".HasValue(), 'The regenerated line must hold the SAF-T file.');
    end;

    local procedure ReadExportedXml(SAFTExportLine: Record "NPR DK SAF-T Cash Export Line"; var Document: XmlDocument; var NamespaceManager: XmlNamespaceManager)
    var
        InStr: InStream;
    begin
        SAFTExportLine.CalcFields("SAF-T File");
        _Assert.IsTrue(SAFTExportLine."SAF-T File".HasValue(), 'The export line must hold the SAF-T file.');
        SAFTExportLine."SAF-T File".CreateInStream(InStr, TextEncoding::UTF8);
        _Assert.IsTrue(XmlDocument.ReadFrom(InStr, Document), 'The SAF-T file must be well-formed XML.');
        NamespaceManager.NameTable(Document.NameTable());
        NamespaceManager.AddNamespace('s', _SAFTNamespaceTxt);
    end;

    local procedure CountNodes(Document: XmlDocument; NamespaceManager: XmlNamespaceManager; XPath: Text): Integer
    var
        Nodes: XmlNodeList;
    begin
        Document.SelectNodes(XPath, NamespaceManager, Nodes);
        exit(Nodes.Count());
    end;

    [ConfirmHandler]
    procedure ConfirmHandler(Question: Text[1024]; var Reply: Boolean)
    var
        ExpectedQuestion: Text;
    begin
        _Assert.AreNotEqual(0, _ExpectedConfirmQuestions.Count(), StrSubstNo('Unexpected confirmation: ''%1''.', Question));
        ExpectedQuestion := _ExpectedConfirmQuestions.Get(1);
        _Assert.IsTrue(StrPos(Question, ExpectedQuestion) > 0, StrSubstNo('Unexpected confirmation. Expected it to contain ''%1'' but got ''%2''.', ExpectedQuestion, Question));
        Reply := _ConfirmReplies.Get(1);
        _ExpectedConfirmQuestions.RemoveAt(1);
        _ConfirmReplies.RemoveAt(1);
    end;

    [MessageHandler]
    procedure MessageHandler(Message: Text[1024])
    begin
        _LastMessage := Message;
    end;
}
