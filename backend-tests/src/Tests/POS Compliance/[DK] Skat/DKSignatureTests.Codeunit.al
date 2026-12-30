codeunit 85490 "NPR DK Signature Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _LibraryDKFiscal: Codeunit "NPR Library DK Fiscal";
        _ExpectedConfirmQuestions: List of [Text];
        _ConfirmReplies: List of [Boolean];

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleEndSignatureVerifiesWithSHA512()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] Skattestyrelsen only accepts RSA-SHA512-3072 signatures (digital-signature guide v1.5.2, section 1).

        // [GIVEN] DK fiscalization with a 3072-bit RSA signing certificate
        // [WHEN] A sale end is logged
        SignSaleEnd(POSAuditLog);

        // [THEN] The signature verifies against the signed data with SHA512
        _Assert.IsTrue(
            DKAuditMgt.VerifySignature(ReadBlob(POSAuditLog, POSAuditLog.FieldNo("Signature Base Value")), Enum::"Hash Algorithm"::SHA512, GetStandardBase64Signature(POSAuditLog)),
            'The sale end signature must be an RSA signature over a SHA512 hash.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleEndRecordsSigningAlgorithm()
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] The audit log records the algorithm and key size the signature was made with.

        // [GIVEN] DK fiscalization with a 3072-bit RSA signing certificate
        // [WHEN] A sale end is logged
        SignSaleEnd(POSAuditLog);

        // [THEN] The entry is marked as RSA-SHA512-3072
        _Assert.AreEqual('RSA-SHA512-3072', POSAuditLog."Certificate Implementation", 'The audit log must record the RSA-SHA512-3072 signing algorithm.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleEndSignsTheDateAndTimeOfTheSale()
    begin
        // [SCENARIO] COM-1676: Skattestyrelsen recomputes the signature from transDate and transTime, so the sale's own date and time must be signed and not the moment the audit log was written.

        // [GIVEN] DK fiscalization and a sale whose date and time have single-digit parts
        // [WHEN] The sale end is logged at a later moment
        // [THEN] The signed date and time are those of the sale, zero-padded as YYYY-MM-DD and hh:mm:ss
        VerifySignedDateAndTime(DMY2Date(5, 3, 2025), 090807T, '2025-03-05', '09:08:07');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleEndSignsMidnightAsZeros()
    begin
        // [SCENARIO] COM-1676: a sale that starts at midnight is signed with 00:00:00 and the date it started on.

        // [GIVEN] DK fiscalization and a sale started at midnight
        // [WHEN] The sale end is logged
        // [THEN] The signed time is 00:00:00
        VerifySignedDateAndTime(DMY2Date(31, 12, 2024), 000000T, '2024-12-31', '00:00:00');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleThatCrossesMidnightIsSignedWithItsStartDateAndTime()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        POSUnit: Record "NPR POS Unit";
        POSSale: Codeunit "NPR POS Sale";
        SalesDocExpMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
        SignedValues: List of [Text];
        StartDate: Date;
    begin
        // [SCENARIO] COM-1676: a sale started just before midnight and ended the next day goes through the POS flow, and is signed with the date and time it started.

        // [GIVEN] DK fiscalization and an open POS sale that was started yesterday just before midnight
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        StartSaleWithCustomer(POSUnit, POSSale, SalePOS);
        StartDate := CalcDate('<-1D>', Today());
        SalePOS.Date := StartDate;
        SalePOS."Start Time" := 235958T;
        SalePOS.Modify();
        POSSale.RefreshCurrent();
        POSSale.GetCurrentSale(SalePOS);

        // [WHEN] The sale is ended today, by exporting it to a sales order
        SalesDocExpMgt.SetDocumentTypeOrder();
        SalesDocExpMgt.ProcessPOSSale(POSSale);
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.SetRange("POS Unit No.", POSUnit."No.");
        POSEntry.FindFirst();

        // [THEN] The signature covers yesterday's date and the start time
        FindCreditSaleEnd(POSEntry, POSAuditLog);
        SignedValues := ReadBlob(POSAuditLog, POSAuditLog.FieldNo("Signature Base Value")).Split(';');
        _Assert.AreEqual(Format(StartDate, 0, '<Year4>-<Month,2>-<Day,2>'), SignedValues.Get(2), 'The signed date must be the day the sale started.');
        _Assert.AreEqual('23:59:58', SignedValues.Get(3), 'The signed time must be the time the sale started.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Signing3072BitRSACertificateIsAccepted()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] A certificate with a 3072-bit RSA key can be used for signing.

        // [GIVEN] DK fiscalization without a signing certificate
        _LibraryDKFiscal.CreateDKAuditSetupWithoutCertificate(POSUnit);

        // [WHEN] A certificate with a 3072-bit RSA key is uploaded
        _Assert.IsTrue(DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA3072TestCert()), 'The 3072-bit certificate must be accepted.');

        // [THEN] The certificate is stored with its thumbprint
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'The uploaded certificate thumbprint must be stored.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Signing2048BitRSACertificateIsStoredAfterConfirmation()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] Existing customers can re-upload their 2048-bit certificate after being warned that Skattestyrelsen requires 3072 bits.

        Initialize();

        // [GIVEN] DK fiscalization without a signing certificate
        _LibraryDKFiscal.CreateDKAuditSetupWithoutCertificate(POSUnit);

        // [WHEN] A certificate with a 2048-bit RSA key is uploaded and the user confirms the warning naming the key size
        EnqueueConfirm('2048-bit RSA key', true);
        _Assert.IsTrue(DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert()), 'The certificate must be stored when the user confirms.');

        // [THEN] The warning was shown once, and the certificate is stored
        AssertAllConfirmsRaised();
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA2048TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'The confirmed certificate must be stored.');
    end;

    [Test]
    [HandlerFunctions('ConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Signing2048BitRSACertificateDeclinedKeepsCurrentCertificate()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] Declining the key-size warning leaves the current certificate in place.

        Initialize();

        // [GIVEN] DK fiscalization with a 3072-bit RSA signing certificate
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);

        // [WHEN] A certificate with a 2048-bit RSA key is uploaded and the user declines the warning naming the key size
        EnqueueConfirm('2048-bit RSA key', false);
        _Assert.IsFalse(DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert()), 'The certificate must not be stored when the user declines.');

        // [THEN] The warning was shown once, and the 3072-bit certificate is still the signing certificate
        AssertAllConfirmsRaised();
        DKFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA3072TestCertThumbprint(), DKFiscalizationSetup."Signing Certificate Thumbprint", 'The current certificate must be kept.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SigningNonRSACertificateIsRejected()
    var
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] Skattestyrelsen requires an RSA key, so a certificate with another key type cannot be uploaded.

        // [GIVEN] DK fiscalization without a signing certificate
        _LibraryDKFiscal.CreateDKAuditSetupWithoutCertificate(POSUnit);

        // [WHEN] A certificate with an EC key is uploaded
        asserterror DKAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetECTestCert());

        // [THEN] The upload is refused because the certificate has no readable RSA key
        _Assert.ExpectedError('does not have a readable RSA key');
        _Assert.ExpectedErrorCode('Dialog');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ExistingRSA2048CertificateKeepsSigning()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] Customers whose 2048-bit certificate was uploaded before the key-size check can keep selling.

        // [GIVEN] DK fiscalization with a 2048-bit RSA certificate that was stored before upload validation existed
        _LibraryDKFiscal.CreateDKAuditSetupWithoutCertificate(POSUnit);
        _LibraryDKFiscal.StoreExistingRSA2048SigningCertificate();

        // [WHEN] A sale end is logged
        LogSaleEnd(POSUnit, POSAuditLog);

        // [THEN] The sale is signed with SHA512 and the audit log records the 2048-bit key that was used
        _Assert.AreEqual('RSA-SHA512-2048', POSAuditLog."Certificate Implementation", 'The audit log must record the actual key size of the existing certificate.');
        _Assert.IsTrue(
            DKAuditMgt.VerifySignature(ReadBlob(POSAuditLog, POSAuditLog.FieldNo("Signature Base Value")), Enum::"Hash Algorithm"::SHA512, GetStandardBase64Signature(POSAuditLog)),
            'A sale signed with an existing 2048-bit certificate must be an RSA signature over a SHA512 hash.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleExportedToSalesOrderIsSigned()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] COM-1863: a POS sale exported to a sales document is a credit sale, which the SAF-T file reports as a cashtransaction, so it must be signed like a direct sale.

        // [GIVEN] DK fiscalization with a 3072-bit RSA signing certificate
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);

        // [WHEN] A POS sale is exported to a sales order
        ExportSaleToSalesOrder(POSUnit, POSEntry);

        // [THEN] The credit sale end is signed in the ticket chain, and the signature verifies with SHA512
        FindCreditSaleEnd(POSEntry, POSAuditLog);
        _Assert.AreEqual('TICKET', POSAuditLog."External Type", 'The credit sale must be signed as a ticket.');
        _Assert.IsTrue(
            DKAuditMgt.VerifySignature(ReadBlob(POSAuditLog, POSAuditLog.FieldNo("Signature Base Value")), Enum::"Hash Algorithm"::SHA512, GetStandardBase64Signature(POSAuditLog)),
            'The credit sale signature must be an RSA signature over a SHA512 hash.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleSignatureContinuesTheChainOfThePOSUnit()
    var
        CreditSaleAuditLog: Record "NPR POS Audit Log";
        DirectSaleAuditLog: Record "NPR POS Audit Log";
        CreditSalePOSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-1863: each signature includes the previous signature of the POS unit, and SAF-T exports direct and credit sales as one sequence of cashtransactions.

        // [GIVEN] DK fiscalization and a signed direct sale on the POS unit
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        LogSaleEnd(POSUnit, DirectSaleAuditLog);

        // [WHEN] A POS sale on the same POS unit is exported to a sales order
        ExportSaleToSalesOrder(POSUnit, CreditSalePOSEntry);

        // [THEN] The credit sale signature chains on the direct sale signature
        FindCreditSaleEnd(CreditSalePOSEntry, CreditSaleAuditLog);
        _Assert.AreEqual(
            ReadBlob(DirectSaleAuditLog, DirectSaleAuditLog.FieldNo("Electronic Signature")),
            ReadBlob(CreditSaleAuditLog, CreditSaleAuditLog.FieldNo("Previous Electronic Signature")),
            'The credit sale must be signed on top of the previous signature of the POS unit.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleIsRecordedInDKAuditLogAuxInfo()
    var
        DKPOSAuditLogAuxInfo: Record "NPR DK POS Audit Log Aux. Info";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-1863: the DK aux info lists the signed transactions and blocks renaming a POS unit or store that has any, so a signed credit sale must be in it.

        // [GIVEN] DK fiscalization with a signing certificate
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);

        // [WHEN] A POS sale is exported to a sales order
        ExportSaleToSalesOrder(POSUnit, POSEntry);

        // [THEN] The credit sale is recorded for its POS unit and store
        DKPOSAuditLogAuxInfo.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.IsTrue(DKPOSAuditLogAuxInfo.FindFirst(), 'The signed credit sale must be recorded in the DK aux info.');
        DKPOSAuditLogAuxInfo.TestField("POS Unit No.", POSUnit."No.");
        DKPOSAuditLogAuxInfo.TestField("POS Store Code", POSUnit."POS Store Code");
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PriceChangeOnACreditSaleRecordsTheCreditSale()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] COM-1863: a price change records how its sale ended, as it does for direct and cancelled sales.

        // [GIVEN] DK fiscalization with a signing certificate
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);

        // [WHEN] A POS sale whose line price was changed is exported to a sales order
        ExportSaleToSalesOrder(POSUnit, POSEntry, true, POSAuditLog);

        // [THEN] The price change records that the sale ended as a credit sale
        POSAuditLog.Find();
        _Assert.IsTrue(
            POSAuditLog."Additional Information".EndsWith(':' + Format(POSEntry."Entry Type"::"Credit Sale")),
            StrSubstNo('The price change must record the credit sale, but its additional information is ''%1''.', POSAuditLog."Additional Information"));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesDocExportWithoutSigningCertificateFailsBeforeTheSalesDocumentIsCreated()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        SalePOS: Record "NPR POS Sale";
        SalesHeader: Record "Sales Header";
        POSSale: Codeunit "NPR POS Sale";
        SalesDocExpMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
    begin
        // [SCENARIO] COM-1863: the credit sale is signed after the sales document export has committed the sales document, so a missing certificate must stop the export before that.

        // [GIVEN] DK fiscalization whose signing certificate is missing
        // Uploading a certificate first clears the signing key an earlier test cached in the single-instance audit codeunit.
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        Clear(DKFiscalizationSetup."Signing Certificate");
        DKFiscalizationSetup."Signing Certificate Thumbprint" := '';
        DKFiscalizationSetup.Modify();

        // [GIVEN] A POS sale with a customer
        StartSaleWithCustomer(POSUnit, POSSale, SalePOS);

        // [WHEN] The POS sale is exported to a sales order
        SalesDocExpMgt.SetDocumentTypeOrder();
        asserterror SalesDocExpMgt.ProcessPOSSale(POSSale);

        // [THEN] The export fails on the missing certificate, no sales order is created and the POS sale stays open
        _Assert.ExpectedError(DKFiscalizationSetup.FieldCaption("Signing Certificate Thumbprint"));
        AssertCertificateLoadFailed();
        SalesHeader.SetRange("Sell-to Customer No.", SalePOS."Customer No.");
        _Assert.RecordIsEmpty(SalesHeader);
        _Assert.IsTrue(SalePOS.Find(), 'The POS sale must stay open when the export fails.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesDocExportWithWrongCertificatePasswordFailsBeforeTheSalesDocumentIsCreated()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        SalePOS: Record "NPR POS Sale";
        SalesHeader: Record "Sales Header";
        POSSale: Codeunit "NPR POS Sale";
        SalesDocExpMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
    begin
        // [SCENARIO] COM-1863: a certificate that cannot be opened with the stored password must stop the sales document export before the sales document is committed.

        // [GIVEN] DK fiscalization whose signing certificate password is wrong
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        DKFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        DKFiscalizationSetup.Modify();

        // [GIVEN] A POS sale with a customer
        StartSaleWithCustomer(POSUnit, POSSale, SalePOS);

        // [WHEN] The POS sale is exported to a sales order
        SalesDocExpMgt.SetDocumentTypeOrder();
        asserterror SalesDocExpMgt.ProcessPOSSale(POSSale);

        // [THEN] The export fails on the certificate, no sales order is created and the POS sale stays open
        // The System App raises its own error text when the certificate cannot be opened with the password, so pin the cause by the call stack.
        AssertCertificateLoadFailed();
        SalesHeader.SetRange("Sell-to Customer No.", SalePOS."Customer No.");
        _Assert.RecordIsEmpty(SalesHeader);
        _Assert.IsTrue(SalePOS.Find(), 'The POS sale must stay open when the export fails.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DocumentPaymentReservationWithoutSigningCertificateFailsBeforeThePayment()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSActEFTDocPayRsrvB: Codeunit "NPR POSActionEFTDocPayRsrvB";
    begin
        // [SCENARIO] COM-1863: the document payment reservation ends in a signed credit sale after the card payment (PAYMENT_2) is authorized,
        // so a missing certificate must stop the reservation when it validates the POS sale, before the payment step.
        // The EFT payment and the front-end workflow cannot be driven here, so this covers the validation the reservation runs first.

        // [GIVEN] DK fiscalization whose signing certificate is missing
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        Clear(DKFiscalizationSetup."Signing Certificate");
        DKFiscalizationSetup."Signing Certificate Thumbprint" := '';
        DKFiscalizationSetup.Modify();

        // [GIVEN] A new, empty POS sale
        StartEmptySale(POSUnit, SalePOS);

        // [WHEN] The document payment reservation validates the POS sale
        asserterror POSActEFTDocPayRsrvB.ValidatePOSSale(SalePOS, '');

        // [THEN] It fails on the missing certificate and no payment line is created
        _Assert.ExpectedError(DKFiscalizationSetup.FieldCaption("Signing Certificate Thumbprint"));
        AssertCertificateLoadFailed();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        _Assert.RecordIsEmpty(SaleLinePOS);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DocumentPaymentReservationWithSigningCertificatePassesValidation()
    var
        POSUnit: Record "NPR POS Unit";
        SalePOS: Record "NPR POS Sale";
        POSActEFTDocPayRsrvB: Codeunit "NPR POSActionEFTDocPayRsrvB";
    begin
        // [SCENARIO] COM-1863: the certificate check must not block a document payment reservation on a DK unit with a valid certificate.

        // [GIVEN] DK fiscalization with a signing certificate and a new, empty POS sale
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        StartEmptySale(POSUnit, SalePOS);

        // [WHEN] The document payment reservation validates the POS sale
        POSActEFTDocPayRsrvB.ValidatePOSSale(SalePOS, '');

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesDocExportPaymentReservationWithoutSigningCertificateFailsBeforeThePayment()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSUnit: Record "NPR POS Unit";
        SalePOS: Record "NPR POS Sale";
        POSActionDocExportB: Codeunit "NPR POS Action: Doc. ExportB";
    begin
        // [SCENARIO] COM-1863: with "POS Payment Reservation" on, SALES_DOC_EXP runs validateSaleBeforeReservation, then the card payment (PAYMENT_2),
        // and only then exports the document and signs the credit sale. A missing certificate must stop it in the validation step, before the payment.
        // The EFT payment and the front-end workflow cannot be driven here, so this covers the validation step the workflow runs first.

        // [GIVEN] DK fiscalization whose signing certificate is missing
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        Clear(DKFiscalizationSetup."Signing Certificate");
        DKFiscalizationSetup."Signing Certificate Thumbprint" := '';
        DKFiscalizationSetup.Modify();

        // [GIVEN] A new, empty POS sale
        StartEmptySale(POSUnit, SalePOS);

        // [WHEN] The sales document export validates the POS sale before the payment reservation
        asserterror POSActionDocExportB.ValidateSaleBeforeReservation(SalePOS);

        // [THEN] It fails on the missing certificate
        _Assert.ExpectedError(DKFiscalizationSetup.FieldCaption("Signing Certificate Thumbprint"));
        AssertCertificateLoadFailed();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SalesDocExportWithAuditLogDisabledDoesNotNeedASigningCertificate()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSUnit: Record "NPR POS Unit";
        SalePOS: Record "NPR POS Sale";
        SalesHeader: Record "Sales Header";
        POSSale: Codeunit "NPR POS Sale";
        SalesDocExpMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
    begin
        // [SCENARIO] COM-1863: nothing is signed when "Audit Log Enabled" is off on the POS audit profile, so the certificate check must not block the export either.

        // [GIVEN] DK fiscalization whose signing certificate is missing
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        DKFiscalizationSetup.Get();
        Clear(DKFiscalizationSetup."Signing Certificate");
        DKFiscalizationSetup."Signing Certificate Thumbprint" := '';
        DKFiscalizationSetup.Modify();

        // [GIVEN] A POS sale with a customer, after which the audit log is switched off on the POS audit profile (a sale cannot start while it is off)
        StartSaleWithCustomer(POSUnit, POSSale, SalePOS);
        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();

        // [WHEN] The POS sale is exported to a sales order
        SalesDocExpMgt.SetDocumentTypeOrder();
        SalesDocExpMgt.ProcessPOSSale(POSSale);

        // [THEN] The sales order is created
        SalesHeader.SetRange("Sell-to Customer No.", SalePOS."Customer No.");
        _Assert.RecordIsNotEmpty(SalesHeader);
    end;

    local procedure StartEmptySale(POSUnit: Record "NPR POS Unit"; var SalePOS: Record "NPR POS Sale")
    var
        Salesperson: Record "Salesperson/Purchaser";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        POSSession: Codeunit "NPR POS Session";
    begin
        POSSession.ClearAll();
        Clear(POSSession);

        UseOwnSalesTicketNos(POSUnit);
        LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSale);
        POSSale.GetCurrentSale(SalePOS);
    end;

    local procedure AssertCertificateLoadFailed()
    begin
        _Assert.IsTrue(StrPos(GetLastErrorCallStack(), 'LoadCertificate') > 0, StrSubstNo('The error must come from loading the DK signing certificate, but it came from: %1', GetLastErrorCallStack()));
    end;

    local procedure ExportSaleToSalesOrder(POSUnit: Record "NPR POS Unit"; var POSEntry: Record "NPR POS Entry")
    var
        PriceChangeAuditLog: Record "NPR POS Audit Log";
    begin
        ExportSaleToSalesOrder(POSUnit, POSEntry, false, PriceChangeAuditLog);
    end;

    local procedure ExportSaleToSalesOrder(POSUnit: Record "NPR POS Unit"; var POSEntry: Record "NPR POS Entry"; ChangePrice: Boolean; var PriceChangeAuditLog: Record "NPR POS Audit Log")
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
        SalesDocExpMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
    begin
        StartSaleWithCustomer(POSUnit, ChangePrice, PriceChangeAuditLog, POSSale, SalePOS);
        SalesDocExpMgt.SetDocumentTypeOrder();
        SalesDocExpMgt.ProcessPOSSale(POSSale);

        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.SetRange("POS Unit No.", POSUnit."No.");
        POSEntry.FindFirst();
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Credit Sale");
    end;

    local procedure StartSaleWithCustomer(POSUnit: Record "NPR POS Unit"; var POSSale: Codeunit "NPR POS Sale"; var SalePOS: Record "NPR POS Sale")
    var
        PriceChangeAuditLog: Record "NPR POS Audit Log";
    begin
        StartSaleWithCustomer(POSUnit, false, PriceChangeAuditLog, POSSale, SalePOS);
    end;

    local procedure StartSaleWithCustomer(POSUnit: Record "NPR POS Unit"; ChangePrice: Boolean; var PriceChangeAuditLog: Record "NPR POS Audit Log"; var POSSale: Codeunit "NPR POS Sale"; var SalePOS: Record "NPR POS Sale")
    var
        Customer: Record Customer;
        Item: Record Item;
        POSStore: Record "NPR POS Store";
        SaleLinePOS: Record "NPR POS Sale Line";
        Salesperson: Record "Salesperson/Purchaser";
        LibrarySales: Codeunit "Library - Sales";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSAuditLogMgt: Codeunit "NPR POS Audit Log Mgt.";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        POSSession.ClearAll();
        Clear(POSSession);

        UseOwnSalesTicketNos(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");
        LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        LibrarySales.CreateCustomerWithAddress(Customer);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, POSUnit, POSStore);
        Item."Unit Price" := 125;
        Item.Modify();

        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSale);
        LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 1);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        if ChangePrice then begin
            // The DK price change subscriber listens to an internal NP Retail event, so log the price change the way it does.
            POSSession.GetSaleLine(POSSaleLine);
            POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
            POSAuditLogMgt.CreateEntryExtended(SaleLinePOS.RecordId(), PriceChangeAuditLog."Action Type"::PRICE_CHANGE, 0, '', SalePOS."Register No.", 'Price changed', StrSubstNo('%1:125:100', Item."No."));
            PriceChangeAuditLog.SetRange("Action Type", PriceChangeAuditLog."Action Type"::PRICE_CHANGE);
            PriceChangeAuditLog.SetRange("Record ID", SaleLinePOS.RecordId());
            PriceChangeAuditLog.FindFirst();
        end;

        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
    end;

    local procedure UseOwnSalesTicketNos(POSUnit: Record "NPR POS Unit")
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        // Each test creates its own POS unit, but the library seeds the random starting number of the receipt No. Series the same way in every test,
        // so the second POS sale in this codeunit would get the receipt number of the first one. Number the receipts after the unique POS unit instead.
        NoSeries.Init();
        NoSeries.Code := CopyStr('DKS' + POSUnit."No.", 1, MaxStrLen(NoSeries.Code));
        NoSeries."Default Nos." := true;
        NoSeries.Insert();
        NoSeriesLine.Init();
        NoSeriesLine."Series Code" := NoSeries.Code;
        NoSeriesLine."Starting No." := CopyStr(NoSeries.Code + '-0001', 1, MaxStrLen(NoSeriesLine."Starting No."));
        NoSeriesLine.Open := true;
        NoSeriesLine.Insert();

        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile."Sales Ticket No. Series" := NoSeries.Code;
        POSAuditProfile.Modify();
    end;

    local procedure FindCreditSaleEnd(POSEntry: Record "NPR POS Entry"; var POSAuditLog: Record "NPR POS Audit Log")
    begin
        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::CREDIT_SALE_END);
        _Assert.IsTrue(POSAuditLog.FindFirst(), 'The credit sale must have a sale end audit record.');
    end;

    local procedure SignSaleEnd(var POSAuditLog: Record "NPR POS Audit Log")
    var
        POSUnit: Record "NPR POS Unit";
    begin
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        LogSaleEnd(POSUnit, POSAuditLog);
    end;

    local procedure VerifySignedDateAndTime(EntryDate: Date; StartingTime: Time; ExpectedDate: Text; ExpectedTime: Text)
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSUnit: Record "NPR POS Unit";
        SignedValues: List of [Text];
    begin
        _LibraryDKFiscal.CreateDKAuditSetup(POSUnit);
        LogSaleEnd(POSUnit, EntryDate, StartingTime, POSAuditLog);

        SignedValues := ReadBlob(POSAuditLog, POSAuditLog.FieldNo("Signature Base Value")).Split(';');
        _Assert.AreEqual(ExpectedDate, SignedValues.Get(2), 'The signed date must be the date of the sale.');
        _Assert.AreEqual(ExpectedTime, SignedValues.Get(3), 'The signed time must be the time of the sale.');
    end;

    local procedure LogSaleEnd(POSUnit: Record "NPR POS Unit"; var POSAuditLog: Record "NPR POS Audit Log")
    begin
        LogSaleEnd(POSUnit, WorkDate(), 120000T, POSAuditLog);
    end;

    local procedure LogSaleEnd(POSUnit: Record "NPR POS Unit"; EntryDate: Date; StartingTime: Time; var POSAuditLog: Record "NPR POS Audit Log")
    var
        POSEntry: Record "NPR POS Entry";
        POSAuditLogMgt: Codeunit "NPR POS Audit Log Mgt.";
        POSSession: Codeunit "NPR POS Session";
    begin
        // An earlier POS test codeunit can leave its POS session open, and the audit log would then read that session's sale.
        POSSession.ClearAll();
        Clear(POSSession);

        // No library helper creates a finished fiscal POS entry without running a full POS sale.
        POSEntry.Init();
        POSEntry."POS Store Code" := POSUnit."POS Store Code";
        POSEntry."POS Unit No." := POSUnit."No.";
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Direct Sale";
        POSEntry."Entry Date" := EntryDate;
        POSEntry."Starting Time" := StartingTime;
        POSEntry."Fiscal No." := 'DKSIGN-1';
        POSEntry."Amount Incl. Tax" := 125;
        POSEntry."Amount Excl. Tax" := 100;
        POSEntry."Post Item Entry Status" := POSEntry."Post Item Entry Status"::"Not To Be Posted";
        POSEntry.Insert();

        POSAuditLogMgt.CreateEntryExtended(POSEntry.RecordId(),POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", POSUnit."No.", '', '');

        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        POSAuditLog.FindFirst();
    end;

    local procedure GetStandardBase64Signature(POSAuditLog: Record "NPR POS Audit Log") Signature: Text
    begin
        // The signature is stored as base64url without padding (tracked separately in COM-1675), so convert it back to standard base64.
        Signature := ConvertStr(ReadBlob(POSAuditLog, POSAuditLog.FieldNo("Electronic Signature")), '_-', '/+');
        while StrLen(Signature) mod 4 <> 0 do
            Signature += '=';
    end;

    local procedure ReadBlob(POSAuditLog: Record "NPR POS Audit Log"; FieldNo: Integer) Content: Text
    var
        RecRef: RecordRef;
        BlobFieldRef: FieldRef;
        TempBlob: Codeunit "Temp Blob";
        InStr: InStream;
        Chunk: Text;
    begin
        RecRef.GetTable(POSAuditLog);
        BlobFieldRef := RecRef.Field(FieldNo);
        BlobFieldRef.CalcField();
        TempBlob.FromFieldRef(BlobFieldRef);
        _Assert.IsTrue(TempBlob.HasValue(), StrSubstNo('%1 must have a value.', BlobFieldRef.Caption()));
        TempBlob.CreateInStream(InStr, TextEncoding::UTF8);
        while not InStr.EOS() do begin
            InStr.ReadText(Chunk);
            Content += Chunk;
        end;
    end;

    local procedure Initialize()
    begin
        Clear(_ExpectedConfirmQuestions);
        Clear(_ConfirmReplies);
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

    [ConfirmHandler]
    procedure ConfirmHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        _Assert.AreNotEqual(0, _ExpectedConfirmQuestions.Count(), StrSubstNo('Unexpected confirmation: ''%1''.', Question));
        _Assert.ExpectedConfirm(_ExpectedConfirmQuestions.Get(1), Question);
        Reply := _ConfirmReplies.Get(1);
        _ExpectedConfirmQuestions.RemoveAt(1);
        _ConfirmReplies.RemoveAt(1);
    end;
}
