codeunit 85672 "NPR NO Fiscal Wizard Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _LibraryDKFiscal: Codeunit "NPR Library DK Fiscal";

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordTypedInWizardIsNotSavedWithoutCertificate()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: a typed password is only saved together with a certificate it opens, so a new company gets no setup row from typing alone
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();

        // [WHEN] The user types a certificate password on the certificate step
        OpenWizardOnCertificateStep(Wizard);
        Wizard.NOCertUploadPage."Signing Certificate Password".SetValue('NewPassword');

        // [THEN] No setup is persisted
        _Assert.IsFalse(NOFiscalizationSetup.Get(), 'NO Fiscalization Setup must not be persisted when only a password is typed.');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordTypedInWizardDoesNotReplacePersistedPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: a typo in the password must not break the stored certificate, which still needs the old password
        // [GIVEN] A persisted setup with an old password
        CreateSetup(NOFiscalizationSetup, 'OldPassword', false);

        // [WHEN] The user types a new password on the certificate step
        OpenWizardOnCertificateStep(Wizard);
        Wizard.NOCertUploadPage."Signing Certificate Password".SetValue('NewPassword');

        // [THEN] The persisted password is still the old one
        NOFiscalizationSetup.Get();
        _Assert.AreEqual('OldPassword', NOFiscalizationSetup."Signing Certificate Password", 'Persisted certificate password');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishAfterStepNavigationDoesNotSaveTypedPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: Finish never saves a typed password without a certificate it opens
        // [GIVEN] A persisted setup with an imported certificate and the password that opens it
        CreateSetup(NOFiscalizationSetup, _LibraryDKFiscal.GetTestCertPassword(), true);

        // [GIVEN] The user typed a new password on the certificate step
        OpenWizardOnCertificateStep(Wizard);
        Wizard.NOCertUploadPage."Signing Certificate Password".SetValue('NewPassword');

        // [WHEN] The user moves to the next step, back to the certificate step, then finishes without uploading a certificate
        Wizard.ActionNext.Invoke();
        Wizard.ActionBack.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionFinish.Invoke();

        // [THEN] The persisted password is still the one that opens the stored certificate
        NOFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), NOFiscalizationSetup."Signing Certificate Password", 'Persisted certificate password after navigation and finish');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishDoesNotSaveTypedPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: Finish does not save a password typed on the certificate step without an upload, so the stored certificate keeps the password that opens it
        // [GIVEN] A persisted setup with an imported certificate and the password that opens it
        CreateSetup(NOFiscalizationSetup, _LibraryDKFiscal.GetTestCertPassword(), true);

        // [GIVEN] The user typed a new password on the certificate step
        OpenWizardOnCertificateStep(Wizard);
        Wizard.NOCertUploadPage."Signing Certificate Password".SetValue('NewPassword');

        // [WHEN] The user goes straight to the end and finishes without uploading a certificate
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionFinish.Invoke();

        // [THEN] The persisted password is still the one that opens the stored certificate
        NOFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), NOFiscalizationSetup."Signing Certificate Password", 'Persisted certificate password after finish');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GoingBackOnNewCompanyKeepsEnableAndSAFTValues()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
        VendorNo: Code[20];
        EmployeeNo: Code[20];
    begin
        // [SCENARIO] COM-1944: on a new company, typing the password must not create a setup row that later overwrites the unsaved wizard values
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();
        VendorNo := CreateVendor();
        EmployeeNo := CreateEmployee();

        // [GIVEN] The user enables fiscalization, types a password and fills the SAF-T fields
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.NOEnableFiscalPage."Enable NO Fiscal".SetValue(true);
        Wizard.ActionNext.Invoke();
        Wizard.NOCertUploadPage."Signing Certificate Password".SetValue('Password');
        Wizard.ActionNext.Invoke();
        Wizard.NOSAFTSetupPage."SAF-T Audit File Sender".SetValue(VendorNo);
        Wizard.NOSAFTSetupPage."SAF-T Contact No.".SetValue(EmployeeNo);

        // [WHEN] The user goes back to the enable step
        Wizard.ActionBack.Invoke();
        Wizard.ActionBack.Invoke();

        // [THEN] Fiscalization is still enabled
        _Assert.IsTrue(Wizard.NOEnableFiscalPage."Enable NO Fiscal".AsBoolean(), 'Enable NO Fiscal after going back');

        // [WHEN] The user goes forward to the SAF-T step again
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();

        // [THEN] The SAF-T values are still there
        _Assert.AreEqual(VendorNo, Wizard.NOSAFTSetupPage."SAF-T Audit File Sender".Value(), 'SAF-T Audit File Sender after going back');
        _Assert.AreEqual(EmployeeNo, Wizard.NOSAFTSetupPage."SAF-T Contact No.".Value(), 'SAF-T Contact No. after going back');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GoingBackAfterUploadOnNewCompanyKeepsEnableAndSAFTValues()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        Wizard: TestPage "NPR Setup NO Fiscal";
        VendorNo: Code[20];
        EmployeeNo: Code[20];
    begin
        // [SCENARIO] COM-1944: on a new company the certificate upload creates the setup row mid-wizard, which must not overwrite the unsaved wizard values on Back
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();
        VendorNo := CreateVendor();
        EmployeeNo := CreateEmployee();

        // [GIVEN] The user enables fiscalization and uploads a certificate on the certificate step
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.NOEnableFiscalPage."Enable NO Fiscal".SetValue(true);
        Wizard.ActionNext.Invoke();
        NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [GIVEN] The user fills the SAF-T fields
        Wizard.ActionNext.Invoke();
        Wizard.NOSAFTSetupPage."SAF-T Audit File Sender".SetValue(VendorNo);
        Wizard.NOSAFTSetupPage."SAF-T Contact No.".SetValue(EmployeeNo);

        // [WHEN] The user moves to the finish step and back to the SAF-T step
        Wizard.ActionNext.Invoke();
        Wizard.ActionBack.Invoke();

        // [THEN] The SAF-T values are still there
        _Assert.AreEqual(VendorNo, Wizard.NOSAFTSetupPage."SAF-T Audit File Sender".Value(), 'SAF-T Audit File Sender after going back');
        _Assert.AreEqual(EmployeeNo, Wizard.NOSAFTSetupPage."SAF-T Contact No.".Value(), 'SAF-T Contact No. after going back');

        // [WHEN] The user goes back to the enable step
        Wizard.ActionBack.Invoke();
        Wizard.ActionBack.Invoke();

        // [THEN] Fiscalization is still enabled
        _Assert.IsTrue(Wizard.NOEnableFiscalPage."Enable NO Fiscal".AsBoolean(), 'Enable NO Fiscal after going back');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishOnNewCompanySavesEnableAndSAFTValues()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
        VendorNo: Code[20];
        EmployeeNo: Code[20];
    begin
        // [SCENARIO] COM-1944: running the whole wizard on a new company saves the values entered in the wizard
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();
        VendorNo := CreateVendor();
        EmployeeNo := CreateEmployee();

        // [GIVEN] The user enables fiscalization, uploads a certificate and fills the SAF-T fields
        OpenWizardAndFillOnNewCompany(Wizard, VendorNo, EmployeeNo);

        // [WHEN] The user finishes the wizard
        Wizard.ActionNext.Invoke();
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled after the certificate upload.');
        Wizard.ActionFinish.Invoke();

        // [THEN] The saved setup holds the wizard values
        VerifySavedWizardValues(VendorNo, EmployeeNo);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishOnNewCompanyAfterGoingBackSavesEnableAndSAFTValues()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
        VendorNo: Code[20];
        EmployeeNo: Code[20];
    begin
        // [SCENARIO] COM-1944: going back and forth before Finish on a new company still saves the values entered in the wizard
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();
        VendorNo := CreateVendor();
        EmployeeNo := CreateEmployee();

        // [GIVEN] The user enables fiscalization, uploads a certificate and fills the SAF-T fields
        OpenWizardAndFillOnNewCompany(Wizard, VendorNo, EmployeeNo);

        // [GIVEN] The user goes back to the enable step and forward to the finish step again
        Wizard.ActionNext.Invoke();
        Wizard.ActionBack.Invoke();
        Wizard.ActionBack.Invoke();
        Wizard.ActionBack.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();

        // [WHEN] The user finishes the wizard
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled after the certificate upload.');
        Wizard.ActionFinish.Invoke();

        // [THEN] The saved setup holds the wizard values
        VerifySavedWizardValues(VendorNo, EmployeeNo);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishIsDisabledWhenOnlyPasswordIsEntered()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: the wizard must not complete without an imported certificate
        // [GIVEN] Fiscalization enabled, SAF-T filled and a password, but no certificate
        CreateSetup(NOFiscalizationSetup, 'Password', false);

        // [WHEN] The user reaches the finish step
        OpenWizardOnFinishStep(Wizard);

        // [THEN] Finish is disabled
        _Assert.IsFalse(Wizard.ActionFinish.Enabled(), 'Finish must be disabled without an imported certificate.');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishIsDisabledWhenThumbprintHasNoCertificate()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: a thumbprint left behind without the certificate BLOB does not complete the certificate step
        // [GIVEN] Fiscalization enabled, SAF-T filled, a password and a thumbprint, but no certificate BLOB
        CreateSetup(NOFiscalizationSetup, 'Password', false);
        NOFiscalizationSetup."Signing Certificate Thumbprint" := 'THUMBPRINT';
        NOFiscalizationSetup.Modify();

        // [WHEN] The user reaches the finish step
        OpenWizardOnFinishStep(Wizard);

        // [THEN] Finish is disabled
        _Assert.IsFalse(Wizard.ActionFinish.Enabled(), 'Finish must be disabled when only the thumbprint is stored.');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishIsEnabledWhenCertificateIsImported()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: an imported certificate (BLOB and thumbprint) completes the certificate step
        // [GIVEN] Fiscalization enabled, SAF-T filled, a password and an imported certificate
        CreateSetup(NOFiscalizationSetup, _LibraryDKFiscal.GetTestCertPassword(), true);

        // [WHEN] The user reaches the finish step
        OpenWizardOnFinishStep(Wizard);

        // [THEN] Finish is enabled
        _Assert.IsTrue(Wizard.ActionFinish.Enabled(), 'Finish must be enabled with an imported certificate.');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UploadWithoutPasswordOnNewCompanyAsksForPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: uploading before typing a password on a new company explains what is missing instead of failing on the missing setup row
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();

        // [WHEN] The user chooses Upload Certificate without a password
        OpenWizardOnCertificateStep(Wizard);
        asserterror Wizard.NOCertUploadPage.UploadCertificate.Invoke();

        // [THEN] The error asks for the password
        _Assert.ExpectedError(PasswordMissingError());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetSigningCertificateSavesPasswordCertificateAndThumbprint()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] COM-1944: the uploaded certificate is saved together with the password that opened it
        // [GIVEN] A persisted setup with an old password and no certificate
        CreateSetup(NOFiscalizationSetup, 'OldPassword', false);

        // [WHEN] A certificate is uploaded with its password
        NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [THEN] Password, certificate and thumbprint are saved together and the other fields are kept
        NOFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), NOFiscalizationSetup."Signing Certificate Password", 'Persisted certificate password');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA2048TestCertThumbprint(), NOFiscalizationSetup."Signing Certificate Thumbprint", 'Persisted certificate thumbprint');
        _Assert.IsTrue(NOFiscalizationSetup."Signing Certificate".HasValue(), 'Persisted certificate');
        _Assert.IsTrue(NOFiscalizationSetup."Enable NO Fiscal", 'Enable NO Fiscal must be kept');
        _Assert.AreEqual('SENDER', NOFiscalizationSetup."SAF-T Audit File Sender", 'SAF-T Audit File Sender must be kept');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetSigningCertificateCreatesSetupOnNewCompany()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] COM-1944: uploading on a new company creates the setup instead of failing on the missing row
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();

        // [WHEN] A certificate is uploaded with its password
        NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [THEN] The setup exists with password, certificate and thumbprint
        _Assert.IsTrue(NOFiscalizationSetup.Get(), 'NO Fiscalization Setup must be created by the upload.');
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), NOFiscalizationSetup."Signing Certificate Password", 'Persisted certificate password');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA2048TestCertThumbprint(), NOFiscalizationSetup."Signing Certificate Thumbprint", 'Persisted certificate thumbprint');
        _Assert.IsTrue(NOFiscalizationSetup."Signing Certificate".HasValue(), 'Persisted certificate');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetSigningCertificateWithWrongPasswordFails()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] COM-1944: a certificate that the typed password does not open is rejected with a clear error
        // [GIVEN] A persisted setup
        CreateSetup(NOFiscalizationSetup, 'OldPassword', false);

        // [WHEN] A certificate is uploaded with a wrong password
        asserterror NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), 'WrongPassword');

        // [THEN] The error names the password
        _Assert.ExpectedError(StrSubstNo('could not be opened with the %1', NOFiscalizationSetup.FieldCaption("Signing Certificate Password")));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetSigningCertificateWithoutPasswordAsksForPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] COM-1944: an empty password is rejected with a clear error
        // [GIVEN] No NO Fiscalization Setup exists
        NOFiscalizationSetup.DeleteAll();

        // [WHEN] A certificate is uploaded without a password
        asserterror NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), '');

        // [THEN] The error asks for the password
        _Assert.ExpectedError(PasswordMissingError());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SigningWithCertificateThePasswordDoesNotOpenFailsClearly()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] A stored certificate that the stored password does not open stops signing with an error that says what to fix
        // [GIVEN] A certificate uploaded in this session, so the signing key cached in the single-instance codeunit is cleared
        NOFiscalizationSetup.DeleteAll();
        NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [GIVEN] The stored password no longer opens the stored certificate
        NOFiscalizationSetup.Get();
        NOFiscalizationSetup."Signing Certificate Password" := 'WrongPassword';
        NOFiscalizationSetup.Modify();

        // [WHEN] The certificate is loaded for signing
        asserterror NOAuditMgt.VerifySignature('DATA', Enum::"Hash Algorithm"::SHA1, 'AAAA');

        // [THEN] The error names the certificate password
        _Assert.ExpectedError(StrSubstNo('could not be loaded with the %1', NOFiscalizationSetup.FieldCaption("Signing Certificate Password")));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishIsDisabledWhenSavedPasswordDoesNotOpenCertificate()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: the wizard must not complete when the saved password does not open the saved certificate, because every sale would then fail to sign
        // [GIVEN] Fiscalization enabled, SAF-T filled and a real certificate stored with a password that does not open it
        CreateSetup(NOFiscalizationSetup, 'WrongPassword', true);

        // [WHEN] The user reaches the finish step
        OpenWizardOnFinishStep(Wizard);

        // [THEN] Finish is disabled
        _Assert.IsFalse(Wizard.ActionFinish.Enabled(), 'Finish must be disabled when the saved password does not open the saved certificate.');
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UploadInWizardUsesTypedPasswordNotSavedPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: the wizard uploads with the password typed on the certificate step, not with the saved one
        // [GIVEN] A persisted setup with a saved password
        CreateSetup(NOFiscalizationSetup, 'OldPassword', false);

        // [WHEN] The user chooses Upload Certificate on the certificate step without typing a password
        OpenWizardOnCertificateStep(Wizard);
        asserterror Wizard.NOCertUploadPage.UploadCertificate.Invoke();

        // [THEN] The upload asks for the password instead of using the saved one
        _Assert.ExpectedError(PasswordMissingError());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetSigningCertificateRejectsNonRSACertificate()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] NO signing uses an RSA key, so a certificate with another key type is refused at upload instead of failing at the first sale
        // [GIVEN] A persisted setup without a certificate
        CreateSetup(NOFiscalizationSetup, 'OldPassword', false);

        // [WHEN] A certificate with an EC key is uploaded
        asserterror NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetECTestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [THEN] The upload is refused
        _Assert.ExpectedError('does not have an RSA key');
    end;

    [Test]
    [HandlerFunctions('ConfirmNoHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PasswordTypedInWizardIsKeptAfterGoingBack()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        Wizard: TestPage "NPR Setup NO Fiscal";
    begin
        // [SCENARIO] COM-1944: going to the next step and back keeps the password typed on the certificate step, so the upload still uses it
        // [GIVEN] A stored certificate without a saved password
        CreateSetup(NOFiscalizationSetup, '', true);

        // [GIVEN] The user types a password on the certificate step, moves to the next step and back
        OpenWizardOnCertificateStep(Wizard);
        Wizard.NOCertUploadPage."Signing Certificate Password".SetValue('NewPassword');
        Wizard.ActionNext.Invoke();
        Wizard.ActionBack.Invoke();

        // [WHEN] The user chooses Upload Certificate
        Wizard.NOCertUploadPage.UploadCertificate.Invoke();

        // [THEN] The typed password passes the password check and the user is asked to overwrite the stored certificate, which the handler declines
        Wizard.Close();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UploadedCertificateSignsData()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        Signature: Text;
    begin
        // [SCENARIO] COM-1944: the certificate saved by the upload can be loaded and used to sign at sale end
        // [GIVEN] A certificate uploaded with its password
        NOFiscalizationSetup.DeleteAll();
        NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());

        // [GIVEN] The signing key is loaded from the saved setup
        _Assert.IsTrue(NOAuditMgt.IsSigningCertificateUsable(), 'The uploaded certificate must be usable.');
        if NOAuditMgt.VerifySignature('DATA', Enum::"Hash Algorithm"::SHA1, NOAuditMgt.CalculateHash('DATA')) then;

        // [WHEN] Data is signed
        Signature := NOAuditMgt.SignData('DATA');

        // [THEN] The signature verifies with the saved certificate
        _Assert.IsTrue(NOAuditMgt.VerifySignature('DATA', Enum::"Hash Algorithm"::SHA1, Signature), 'The signature made with the uploaded certificate must verify.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupCardDoesNotSaveTypedPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        SetupCard: TestPage "NPR NO Fiscalization Setup";
    begin
        // [SCENARIO] COM-1944: a password typed on the setup card is not saved on its own, so a typo cannot break the stored certificate
        // [GIVEN] A persisted setup with an imported certificate and the password that opens it
        CreateSetup(NOFiscalizationSetup, _LibraryDKFiscal.GetTestCertPassword(), true);

        // [WHEN] The user types another password on the setup card and closes it
        SetupCard.OpenEdit();
        SetupCard."Signing Certificate Password".SetValue('Typo');
        SetupCard.Close();

        // [THEN] The saved password still opens the saved certificate
        NOFiscalizationSetup.Get();
        _Assert.AreEqual(_LibraryDKFiscal.GetTestCertPassword(), NOFiscalizationSetup."Signing Certificate Password", 'Persisted certificate password after editing the card');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupCardUploadUsesTypedPassword()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        SetupCard: TestPage "NPR NO Fiscalization Setup";
    begin
        // [SCENARIO] COM-1944: the setup card uploads with the password typed on the card, not with the saved one
        // [GIVEN] A persisted setup with a saved password
        CreateSetup(NOFiscalizationSetup, 'OldPassword', false);

        // [WHEN] The user chooses Upload Certificate on the card without typing a password
        SetupCard.OpenEdit();
        asserterror SetupCard.UploadCertificate.Invoke();

        // [THEN] The upload asks for the password instead of using the saved one
        _Assert.ExpectedError(PasswordMissingError());
    end;

    [ConfirmHandler]
    procedure ConfirmNoHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        Reply := false;
    end;

    local procedure PasswordMissingError(): Text
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
    begin
        exit(StrSubstNo('Enter the %1 before you upload the certificate.', NOFiscalizationSetup.FieldCaption("Signing Certificate Password")));
    end;

    local procedure OpenWizardAndFillOnNewCompany(var Wizard: TestPage "NPR Setup NO Fiscal"; VendorNo: Code[20]; EmployeeNo: Code[20])
    var
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.NOEnableFiscalPage."Enable NO Fiscal".SetValue(true);
        Wizard.ActionNext.Invoke();
        NOAuditMgt.SetSigningCertificate(_LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetTestCertPassword());
        Wizard.ActionNext.Invoke();
        Wizard.NOSAFTSetupPage."SAF-T Audit File Sender".SetValue(VendorNo);
        Wizard.NOSAFTSetupPage."SAF-T Contact No.".SetValue(EmployeeNo);
    end;

    local procedure VerifySavedWizardValues(VendorNo: Code[20]; EmployeeNo: Code[20])
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
    begin
        NOFiscalizationSetup.Get();
        _Assert.IsTrue(NOFiscalizationSetup."Enable NO Fiscal", 'Saved Enable NO Fiscal');
        _Assert.AreEqual(VendorNo, NOFiscalizationSetup."SAF-T Audit File Sender", 'Saved SAF-T Audit File Sender');
        _Assert.AreEqual(EmployeeNo, NOFiscalizationSetup."SAF-T Contact No.", 'Saved SAF-T Contact No.');
        _Assert.AreEqual(_LibraryDKFiscal.GetRSA2048TestCertThumbprint(), NOFiscalizationSetup."Signing Certificate Thumbprint", 'Saved certificate thumbprint');
    end;

    local procedure CreateVendor(): Code[20]
    var
        Vendor: Record Vendor;
    begin
        Vendor.Init();
        Vendor."No." := 'NOWIZVENDOR';
        if not Vendor.Insert() then;
        exit(Vendor."No.");
    end;

    local procedure CreateEmployee(): Code[20]
    var
        Employee: Record Employee;
    begin
        Employee.Init();
        Employee."No." := 'NOWIZEMPLOYEE';
        if not Employee.Insert() then;
        exit(Employee."No.");
    end;

    local procedure CreateSetup(var NOFiscalizationSetup: Record "NPR NO Fiscalization Setup"; Password: Text[250]; WithCertificate: Boolean)
    begin
        NOFiscalizationSetup.DeleteAll();
        NOFiscalizationSetup.Init();
        NOFiscalizationSetup."Enable NO Fiscal" := true;
        NOFiscalizationSetup."SAF-T Audit File Sender" := 'SENDER';
        NOFiscalizationSetup."SAF-T Contact No." := 'CONTACT';
        NOFiscalizationSetup."Signing Certificate Password" := Password;
        NOFiscalizationSetup.Insert();
        if WithCertificate then
            StoreCertificate(NOFiscalizationSetup, _LibraryDKFiscal.GetRSA2048TestCert(), _LibraryDKFiscal.GetRSA2048TestCertThumbprint());
    end;

    local procedure StoreCertificate(var NOFiscalizationSetup: Record "NPR NO Fiscalization Setup"; Base64Cert: Text; Thumbprint: Text[250])
    var
        OStream: OutStream;
    begin
        NOFiscalizationSetup."Signing Certificate".CreateOutStream(OStream, TextEncoding::UTF8);
        OStream.Write(Base64Cert);
        NOFiscalizationSetup."Signing Certificate Thumbprint" := Thumbprint;
        NOFiscalizationSetup.Modify();
    end;

    local procedure OpenWizardOnCertificateStep(var Wizard: TestPage "NPR Setup NO Fiscal")
    begin
        Wizard.OpenEdit();
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
    end;

    local procedure OpenWizardOnFinishStep(var Wizard: TestPage "NPR Setup NO Fiscal")
    begin
        OpenWizardOnCertificateStep(Wizard);
        Wizard.ActionNext.Invoke();
        Wizard.ActionNext.Invoke();
    end;
}
