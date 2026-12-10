codeunit 85197 "NPR AT Receipt Mgt. Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        Item: Record Item;
        ATCashRegister: Record "NPR AT Cash Register";
        POSPaymentMethod: Record "NPR POS Payment Method";
        POSUnit: Record "NPR POS Unit";
        Salesperson: Record "Salesperson/Purchaser";
        _VoucherType: Record "NPR NpRv Voucher Type";
        Assert: Codeunit Assert;
        POSSession: Codeunit "NPR POS Session";
        _ItemVATBusPostingGroup: Code[20];
        Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ValidateReceipt()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        ATFiskalyCommunication: Codeunit "NPR AT Fiskaly Communication";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        ReceiptShouldBeValidatedErr: Label 'Receipt should be validated.', Locked = true;
    begin
        // [SCENARIO] Checks validating of receipt with successful response from Fiskaly
        // [GIVEN] POS and AT audit setup
        InitializeData();

        // [GIVEN] Control transaction POS Audit Log for initialization receipt exists
        InsertATPOSAuditLogAuxInfo(ATCashRegister, POSUnit, ATPOSAuditLogAuxInfo, Enum::"NPR AT Receipt Type"::INITIALIZATION);

        // [WHEN] Validating receipt at Fiskaly
        BindSubscription(ATFiscalLibrary);
        ATFiskalyCommunication.ValidateReceipt(ATPOSAuditLogAuxInfo);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] Control transaction POS Audit Log for initialization receipt is validated from FinanzOnline
        Assert.AreEqual(ATPOSAuditLogAuxInfo."FON Receipt Validation Status", ATPOSAuditLogAuxInfo."FON Receipt Validation Status"::SUCCESS, ReceiptShouldBeValidatedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo."Validated At" <> 0DT, ReceiptShouldBeValidatedErr);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SignReceipt()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        POSEntryNo: Integer;
        SalesShouldBeSignedErr: Label 'Sales should be signed.', Locked = true;
    begin
        // [SCENARIO] Checks signing of AT POS Audit Log Aux. Info record with successful response from Fiskaly for successful cash sales
        // [GIVEN] POS and AT audit setup
        InitializeData();

        // [WHEN] Ending normal cash sale
        POSEntryNo := DoItemSale();

        // [THEN] For normal cash sale AT Audit Log is created and signed
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", POSEntryNo);
        ATPOSAuditLogAuxInfo.FindFirst();
        Assert.IsFalse(IsNullGuid(ATPOSAuditLogAuxInfo."AT SCU Id"), SalesShouldBeSignedErr);
        Assert.IsFalse(IsNullGuid(ATPOSAuditLogAuxInfo."AT Cash Register Id"), SalesShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo."AT Cash Register Serial Number" <> '', SalesShouldBeSignedErr);
        Assert.AreEqual(ATPOSAuditLogAuxInfo."Receipt Type", ATPOSAuditLogAuxInfo."Receipt Type"::NORMAL, SalesShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, SalesShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo.GetQRCode() <> '', SalesShouldBeSignedErr);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SignControlReceipt()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        ATFiskalyCommunication: Codeunit "NPR AT Fiskaly Communication";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        ControlReceiptShouldBeSignedErr: Label 'Control receipt should be signed.', Locked = true;
    begin
        // [SCENARIO] Checks signing of control AT POS Audit Log Aux. Info record with successful response from Fiskaly
        // [GIVEN] POS and AT audit setup
        InitializeData();

        // [GIVEN] Control transaction POS Audit Log for initialization receipt exists
        InsertATPOSAuditLogAuxInfo(ATCashRegister, POSUnit, ATPOSAuditLogAuxInfo, Enum::"NPR AT Receipt Type"::NORMAL);

        // [WHEN] Signing control receipt at Fiskaly
        BindSubscription(ATFiscalLibrary);
        ATFiskalyCommunication.SignControlReceipt(ATPOSAuditLogAuxInfo);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] Control transaction POS Audit Log is signed from Fiskaly
        Assert.AreEqual(ATPOSAuditLogAuxInfo."Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"Control Transaction", ControlReceiptShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo."POS Entry No." = 0, ControlReceiptShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo."Amount Incl. Tax" = 0, ControlReceiptShouldBeSignedErr);
        Assert.IsFalse(IsNullGuid(ATPOSAuditLogAuxInfo."AT SCU Id"), ControlReceiptShouldBeSignedErr);
        Assert.IsFalse(IsNullGuid(ATPOSAuditLogAuxInfo."AT Cash Register Id"), ControlReceiptShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo."AT Cash Register Serial Number" <> '', ControlReceiptShouldBeSignedErr);
        Assert.AreEqual(ATPOSAuditLogAuxInfo."Receipt Type", ATPOSAuditLogAuxInfo."Receipt Type"::NORMAL, ControlReceiptShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, ControlReceiptShouldBeSignedErr);
        Assert.IsTrue(ATPOSAuditLogAuxInfo.GetQRCode() <> '', ControlReceiptShouldBeSignedErr);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithUnmappedTaxableVoucherIsStoppedBeforeCommit()
    var
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] COM-1969: a taxable voucher whose VAT posting setup has no AT mapping stops the sale before it is committed
        // [GIVEN] POS and AT audit setup, with the item and the payment method mapped
        InitializeData();

        // [GIVEN] The voucher account uses a taxable VAT posting setup with its own VAT identifier and no AT mapping
        SetGLAccountTaxable(_VoucherType."Account No.", VATPostingSetup);

        // [GIVEN] A sale with the mapped item and the unmapped voucher
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        POSMockLibrary.CreateVoucherLine(POSSession, _VoucherType.Code, 1, 5, '', 0);

        // [WHEN] Ending the sale
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        asserterror POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price" + 5, '', false);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] The missing mapping is reported and no POS entry is committed for the sale
        Assert.IsTrue(GetLastErrorText().Contains(ATVATPostingSetupMap.TableCaption()), GetLastErrorText());
        Assert.IsTrue(GetLastErrorText().Contains(VATPostingSetup."VAT Prod. Posting Group"), GetLastErrorText());
        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        Assert.RecordIsEmpty(POSEntry);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithMappedTaxableVoucherIsSigned()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        // [SCENARIO] COM-1969: a taxable voucher with a mapped VAT posting setup can be sold and the receipt is signed
        // [GIVEN] POS and AT audit setup
        InitializeData();

        // [GIVEN] The voucher account uses a taxable VAT posting setup that is mapped to an AT VAT rate
        SetGLAccountTaxable(_VoucherType."Account No.", VATPostingSetup);
        InsertATVATPostingSetupMap(VATPostingSetup, Enum::"NPR AT VAT Rate"::REDUCED_1);

        // [WHEN] Selling the item and the voucher
        // [THEN] The sale ends and its receipt is signed
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", DoItemAndVoucherSale());
        ATPOSAuditLogAuxInfo.FindFirst();
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, 'Receipt with a mapped taxable voucher should be signed.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithNonTaxableVoucherNeedsNoVATMapping()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        GLAccount: Record "G/L Account";
    begin
        // [SCENARIO] COM-1969: a multi-purpose voucher on a G/L account without posting setup has no VAT line, so it needs no AT VAT mapping
        // [GIVEN] POS and AT audit setup
        InitializeData();

        // [GIVEN] The voucher account has no general posting type, so the voucher line carries no VAT
        GLAccount.Get(_VoucherType."Account No.");
        GLAccount."Gen. Posting Type" := GLAccount."Gen. Posting Type"::" ";
        GLAccount.Modify();
        Commit();

        // [WHEN] Selling the item and the voucher
        // [THEN] The sale ends and its receipt is signed
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", DoItemAndVoucherSale());
        ATPOSAuditLogAuxInfo.FindFirst();
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, 'Receipt with a non-taxable voucher should be signed.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleIsSignedWhenUnmappedSetupSharesVATIdentifier()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        ItemVATPostingSetup: Record "VAT Posting Setup";
        VATBusinessPostingGroup: Record "VAT Business Posting Group";
        VATPostingSetup: Record "VAT Posting Setup";
        SharedIdentifierBusGroupLbl: Label 'AAAT1969', Locked = true;
    begin
        // [SCENARIO] COM-1969: an unmapped VAT posting setup that shares the item's VAT identifier must not break signing of a correctly mapped sale
        // [GIVEN] POS and AT audit setup, with the item's VAT posting setup mapped
        InitializeData();
        ItemVATPostingSetup.Get(_ItemVATBusPostingGroup, Item."VAT Prod. Posting Group");

        // [GIVEN] Another VAT posting setup with the same VAT identifier, initialized in the mapping without an AT VAT rate and sorted before the item's mapping
        if not VATBusinessPostingGroup.Get(SharedIdentifierBusGroupLbl) then begin
            VATBusinessPostingGroup.Init();
            VATBusinessPostingGroup.Code := SharedIdentifierBusGroupLbl;
            VATBusinessPostingGroup.Insert();
        end;
        if not VATPostingSetup.Get(SharedIdentifierBusGroupLbl, ItemVATPostingSetup."VAT Prod. Posting Group") then begin
            VATPostingSetup := ItemVATPostingSetup;
            VATPostingSetup."VAT Bus. Posting Group" := SharedIdentifierBusGroupLbl;
            VATPostingSetup.Insert();
        end;
        if not ATVATPostingSetupMap.Get(SharedIdentifierBusGroupLbl, ItemVATPostingSetup."VAT Prod. Posting Group") then begin
            ATVATPostingSetupMap.Init();
            ATVATPostingSetupMap."VAT Bus. Posting Group" := SharedIdentifierBusGroupLbl;
            ATVATPostingSetupMap."VAT Prod. Posting Group" := ItemVATPostingSetup."VAT Prod. Posting Group";
            ATVATPostingSetupMap.Insert();
        end;
        ATVATPostingSetupMap."VAT Identifier" := ItemVATPostingSetup."VAT Identifier";
        ATVATPostingSetupMap."AT VAT Rate" := ATVATPostingSetupMap."AT VAT Rate"::" ";
        ATVATPostingSetupMap.Modify();
        Commit();

        // [WHEN] Selling the mapped item
        // [THEN] The sale ends and its receipt is signed
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", DoItemSale());
        ATPOSAuditLogAuxInfo.FindFirst();
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, 'Receipt should be signed.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleIsSignedWithItsOwnATVATRateWhenAnotherSetupSharesVATIdentifier()
    var
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        ItemVATPostingSetup: Record "VAT Posting Setup";
        VATBusinessPostingGroup: Record "VAT Business Posting Group";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        SignBody: JsonObject;
        VATRateToken: JsonToken;
        SharedIdentifierBusGroupLbl: Label 'AAAT1969A', Locked = true;
    begin
        // [SCENARIO] COM-1969: signing sends the AT VAT rate of the sale's own VAT posting setup, not the rate of another setup that shares its VAT identifier
        // [GIVEN] POS and AT audit setup, with the item's VAT posting setup mapped to STANDARD
        InitializeData();
        ItemVATPostingSetup.Get(_ItemVATBusPostingGroup, Item."VAT Prod. Posting Group");

        // [GIVEN] Another VAT posting setup with the same VAT identifier, mapped to REDUCED_1 and sorted before the item's mapping
        if not VATBusinessPostingGroup.Get(SharedIdentifierBusGroupLbl) then begin
            VATBusinessPostingGroup.Init();
            VATBusinessPostingGroup.Code := SharedIdentifierBusGroupLbl;
            VATBusinessPostingGroup.Insert();
        end;
        if not VATPostingSetup.Get(SharedIdentifierBusGroupLbl, ItemVATPostingSetup."VAT Prod. Posting Group") then begin
            VATPostingSetup := ItemVATPostingSetup;
            VATPostingSetup."VAT Bus. Posting Group" := SharedIdentifierBusGroupLbl;
            VATPostingSetup.Insert();
        end;
        if not ATVATPostingSetupMap.Get(SharedIdentifierBusGroupLbl, ItemVATPostingSetup."VAT Prod. Posting Group") then begin
            ATVATPostingSetupMap.Init();
            ATVATPostingSetupMap."VAT Bus. Posting Group" := SharedIdentifierBusGroupLbl;
            ATVATPostingSetupMap."VAT Prod. Posting Group" := ItemVATPostingSetup."VAT Prod. Posting Group";
            ATVATPostingSetupMap.Insert();
        end;
        ATVATPostingSetupMap."VAT Identifier" := ItemVATPostingSetup."VAT Identifier";
        ATVATPostingSetupMap."AT VAT Rate" := ATVATPostingSetupMap."AT VAT Rate"::REDUCED_1;
        ATVATPostingSetupMap.Modify();
        Commit();

        // [WHEN] Selling the item
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        Assert.IsTrue(POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price", ''), 'Sale not ended as expected.');
        UnbindSubscription(ATFiscalLibrary);
        POSSession.ClearAll();
        Clear(POSSession);

        // [THEN] The signing request carries the item's own AT VAT rate
        SignBody.ReadFrom(ATFiscalLibrary.GetLastSignReceiptBody());
        SignBody.SelectToken('schema.standard_v1.amounts_per_vat_rate[0].vat_rate', VATRateToken);
        Assert.AreEqual('STANDARD', VATRateToken.AsValue().AsText(), ATFiscalLibrary.GetLastSignReceiptBody());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReSigningDoesNotUseATVATRateOfSetupWithAnotherVATPct()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        ItemVATPostingSetup: Record "VAT Posting Setup";
        VATBusinessPostingGroup: Record "VAT Business Posting Group";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        ATFiskalyCommunication: Codeunit "NPR AT Fiskaly Communication";
        ZeroPctBusGroupLbl: Label 'AAAT1969Z', Locked = true;
    begin
        // [SCENARIO] COM-1969: when a receipt is signed again and its own VAT posting setup has no AT VAT rate, signing must not take the rate of another setup that shares the VAT identifier but has a different VAT %
        // [GIVEN] POS and AT audit setup and an ended item sale whose receipt is not signed
        InitializeData();
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", DoItemSale());
        ATPOSAuditLogAuxInfo.FindFirst();
        ATPOSAuditLogAuxInfo.Signed := false;
        ATPOSAuditLogAuxInfo.Modify();

        // [GIVEN] The item's own mapping is gone, and the only mapping with the item's VAT identifier belongs to a 0 % setup mapped to ZERO
        ItemVATPostingSetup.Get(_ItemVATBusPostingGroup, Item."VAT Prod. Posting Group");
        ATVATPostingSetupMap.SetRange("VAT Identifier", ItemVATPostingSetup."VAT Identifier");
        ATVATPostingSetupMap.DeleteAll();
        if not VATBusinessPostingGroup.Get(ZeroPctBusGroupLbl) then begin
            VATBusinessPostingGroup.Init();
            VATBusinessPostingGroup.Code := ZeroPctBusGroupLbl;
            VATBusinessPostingGroup.Insert();
        end;
        if not VATPostingSetup.Get(ZeroPctBusGroupLbl, ItemVATPostingSetup."VAT Prod. Posting Group") then begin
            VATPostingSetup := ItemVATPostingSetup;
            VATPostingSetup."VAT Bus. Posting Group" := ZeroPctBusGroupLbl;
            VATPostingSetup.Insert();
        end;
        VATPostingSetup."VAT %" := 0;
        VATPostingSetup.Modify();
        InsertATVATPostingSetupMap(VATPostingSetup, Enum::"NPR AT VAT Rate"::ZERO);

        // [WHEN] Signing the receipt again
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        asserterror ATFiskalyCommunication.SignReceipt(ATPOSAuditLogAuxInfo);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] Signing stops with an error naming the VAT identifier instead of sending ZERO
        Assert.IsTrue(GetLastErrorText().Contains(ItemVATPostingSetup."VAT Identifier"), GetLastErrorText());
        Assert.AreEqual('', ATFiscalLibrary.GetLastSignReceiptBody(), 'No signing request should be sent.');

        ATVATPostingSetupMap.Get(ZeroPctBusGroupLbl, ItemVATPostingSetup."VAT Prod. Posting Group");
        ATVATPostingSetupMap.Delete();
        InsertATVATPostingSetupMap(ItemVATPostingSetup, Enum::"NPR AT VAT Rate"::STANDARD);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithBlankATVATRateOnTaxableGLPaymentIsStoppedBeforeCommit()
    var
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] COM-1969: a taxed G/L payment line whose AT VAT mapping row exists but has a blank AT VAT rate, as Init VAT Posting Setup creates it, is stopped before the sale is committed
        // [GIVEN] POS and AT audit setup, with the item and the payment method mapped
        InitializeData();

        // [GIVEN] A G/L account with a taxable VAT posting setup whose AT VAT mapping has a blank AT VAT rate
        SetGLAccountTaxable(_VoucherType."Account No.", VATPostingSetup);
        InsertATVATPostingSetupMap(VATPostingSetup, Enum::"NPR AT VAT Rate"::" ");

        // [GIVEN] A sale with the mapped item and a G/L payment line on that account
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        CreateGLPaymentLine(_VoucherType."Account No.", 5, SaleLinePOS);

        // [WHEN] Ending the sale with enough cash
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        asserterror POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price" + 20, '', false);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] The blank AT VAT rate is reported and no POS entry is committed for the sale
        Assert.IsTrue(GetLastErrorText().Contains(ATVATPostingSetupMap.FieldCaption("AT VAT Rate")), GetLastErrorText());
        Assert.IsTrue(GetLastErrorText().Contains(VATPostingSetup."VAT Prod. Posting Group"), GetLastErrorText());
        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        Assert.RecordIsEmpty(POSEntry);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithUnmappedZeroPctGLPaymentWithVATIdentifierIsStoppedBeforeCommit()
    var
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] COM-1969: a 0 % G/L payment line with a VAT identifier still produces a tax line on the receipt, so it needs an AT VAT mapping before the sale is committed
        // [GIVEN] POS and AT audit setup, with the item and the payment method mapped
        InitializeData();

        // [GIVEN] A G/L account with a 0 % VAT posting setup that has its own VAT identifier and no AT mapping
        SetGLAccountTaxable(_VoucherType."Account No.", VATPostingSetup);
        VATPostingSetup."VAT %" := 0;
        VATPostingSetup.Modify();
        Commit();

        // [GIVEN] A sale with the mapped item and a G/L payment line on that account that carries no VAT
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        CreateGLPaymentLine(_VoucherType."Account No.", 5, SaleLinePOS);
        Assert.AreEqual(SaleLinePOS."Amount Including VAT", SaleLinePOS.Amount, 'The G/L payment line should carry no VAT.');
        Assert.AreEqual(VATPostingSetup."VAT Identifier", SaleLinePOS."VAT Identifier", 'The G/L payment line should carry the VAT identifier.');

        // [WHEN] Ending the sale with enough cash
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        asserterror POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price" + 20, '', false);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] The missing mapping is reported and no POS entry is committed for the sale
        Assert.IsTrue(GetLastErrorText().Contains(ATVATPostingSetupMap.TableCaption()), GetLastErrorText());
        Assert.IsTrue(GetLastErrorText().Contains(VATPostingSetup."VAT Prod. Posting Group"), GetLastErrorText());
        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        Assert.RecordIsEmpty(POSEntry);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithUnmappedTaxableGLPaymentIsStoppedBeforeCommit()
    var
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] COM-1969: any taxed line that the receipt will carry, here a G/L payment line, is checked for an AT VAT mapping before the sale is committed
        // [GIVEN] POS and AT audit setup, with the item and the payment method mapped
        InitializeData();

        // [GIVEN] A G/L account with a taxable VAT posting setup that has its own VAT identifier and no AT mapping
        SetGLAccountTaxable(_VoucherType."Account No.", VATPostingSetup);

        // [GIVEN] A sale with the mapped item and a G/L payment line on that account
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        CreateGLPaymentLine(_VoucherType."Account No.", 5, SaleLinePOS);
        Assert.AreNotEqual(SaleLinePOS."Amount Including VAT", SaleLinePOS.Amount, 'The G/L payment line should carry VAT.');

        // [WHEN] Ending the sale with enough cash
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        asserterror POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price" + 20, '', false);
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] The missing mapping is reported and no POS entry is committed for the sale
        Assert.IsTrue(GetLastErrorText().Contains(ATVATPostingSetupMap.TableCaption()), GetLastErrorText());
        Assert.IsTrue(GetLastErrorText().Contains(VATPostingSetup."VAT Prod. Posting Group"), GetLastErrorText());
        Assert.IsTrue(GetLastErrorText().Contains(_VoucherType."Account No."), GetLastErrorText());
        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        Assert.RecordIsEmpty(POSEntry);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithRoundingOnUnmappedAccountIsSigned()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSale: Record "NPR POS Sale";
        POSStore: Record "NPR POS Store";
        ReturnPOSPaymentMethod: Record "NPR POS Payment Method";
        RoundingPOSPaymentMethod: Record "NPR POS Payment Method";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMasterDataLibrary: Codeunit "NPR Library - POS Master Data";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] COM-1969: a rounding line carries no tax and is not signed per VAT rate, so its account needs no AT VAT mapping
        // [GIVEN] POS and AT audit setup, with the item mapped
        InitializeData();

        // [GIVEN] The POS sales rounding account uses a taxable VAT posting setup with its own VAT identifier and no AT mapping
        POSStore.Get(POSUnit."POS Store Code");
        POSStore.GetProfile(POSPostingProfile);
        SetGLAccountTaxable(POSPostingProfile."POS Sales Rounding Account", VATPostingSetup);

        // [GIVEN] A mapped cash payment method whose mapped return payment method gives change in steps of 0.50
        POSMasterDataLibrary.CreatePOSPaymentMethod(ReturnPOSPaymentMethod, ReturnPOSPaymentMethod."Processing Type"::CASH, '', false);
        ReturnPOSPaymentMethod."Rounding Precision" := 0.5;
        ReturnPOSPaymentMethod."Rounding Type" := ReturnPOSPaymentMethod."Rounding Type"::Nearest;
        ReturnPOSPaymentMethod.Modify();
        POSMasterDataLibrary.CreatePOSPaymentMethod(RoundingPOSPaymentMethod, RoundingPOSPaymentMethod."Processing Type"::CASH, '', false);
        RoundingPOSPaymentMethod."Return Payment Method Code" := ReturnPOSPaymentMethod.Code;
        RoundingPOSPaymentMethod.Modify();
        InsertATPOSPaymentMethodMap(ReturnPOSPaymentMethod.Code);
        InsertATPOSPaymentMethodMap(RoundingPOSPaymentMethod.Code);
        Commit();

        // [WHEN] Paying 10.30 for a 10.00 item, so 0.50 change is given and a rounding line of -0.20 is added
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        Assert.IsTrue(POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, RoundingPOSPaymentMethod.Code, Item."Unit Price" + 0.3, '', false), 'Sale not ended as expected.');
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] The sale ends with a rounding line and its receipt is signed
        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Rounding);
        Assert.RecordIsNotEmpty(POSEntrySalesLine);
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", POSEntry."Entry No.");
        ATPOSAuditLogAuxInfo.FindFirst();
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, 'Receipt with a rounding line should be signed.');
        POSSession.ClearAll();
        Clear(POSSession);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithExplodedBOMHeaderOnUnmappedSetupIsSigned()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        BOMHeaderItem: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        POSStore: Record "NPR POS Store";
        SaleLinePOS: Record "NPR POS Sale Line";
        VATPostingSetup: Record "VAT Posting Setup";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSMasterDataLibrary: Codeunit "NPR Library - POS Master Data";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] COM-1969: an auto-exploded BOM header line has unit price 0, so it carries no tax and needs no AT VAT mapping
        // [GIVEN] POS and AT audit setup, with the component item mapped
        InitializeData();

        // [GIVEN] A BOM header item on a taxable VAT posting setup with its own VAT identifier and no AT mapping
        CreateTaxableVATPostingSetup(VATPostingSetup);
        POSStore.Get(POSUnit."POS Store Code");
        POSMasterDataLibrary.CreateItemForPOSSaleUsage(BOMHeaderItem, POSUnit, POSStore);
        BOMHeaderItem."VAT Prod. Posting Group" := VATPostingSetup."VAT Prod. Posting Group";
        BOMHeaderItem."Unit Price" := 25;
        BOMHeaderItem.Modify();
        Commit();

        // [GIVEN] A sale where the header line was exploded the way automatic BOM explosion does it, followed by its mapped component
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, BOMHeaderItem."No.", 1);
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        SaleLinePOS.Validate("Line Type", SaleLinePOS."Line Type"::"BOM List");
        SaleLinePOS."Unit Price" := 0;
        SaleLinePOS.UpdateAmounts(SaleLinePOS);
        SaleLinePOS.Modify(true);
        Assert.AreNotEqual('', SaleLinePOS."VAT Identifier", 'The exploded BOM header line should keep its VAT identifier.');
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);

        // [WHEN] Ending the sale
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        Assert.IsTrue(POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price", '', false), 'Sale not ended as expected.');
        UnbindSubscription(ATFiscalLibrary);

        // [THEN] The sale ends and its receipt is signed
        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();
        ATPOSAuditLogAuxInfo.SetRange("Audit Entry Type", ATPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry");
        ATPOSAuditLogAuxInfo.SetRange("POS Entry No.", POSEntry."Entry No.");
        ATPOSAuditLogAuxInfo.FindFirst();
        Assert.IsTrue(ATPOSAuditLogAuxInfo.Signed, 'Receipt with an exploded BOM header should be signed.');
        POSSession.ClearAll();
        Clear(POSSession);
    end;

    local procedure DoItemAndVoucherSale(): Integer
    var
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        POSMockLibrary.CreateVoucherLine(POSSession, _VoucherType.Code, 1, 5, '', 0);
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        Assert.IsTrue(POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price" + 5, '', false), 'Sale not ended as expected.');
        UnbindSubscription(ATFiscalLibrary);

        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();
        POSSession.ClearAll();
        Clear(POSSession);
        exit(POSEntry."Entry No.");
    end;

    local procedure CreateGLPaymentLine(GLAccountNo: Code[20]; Amount: Decimal; var SaleLinePOS: Record "NPR POS Sale Line")
    var
        POSSaleLine: Codeunit "NPR POS Sale Line";
    begin
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetNewSaleLine(SaleLinePOS);
        SaleLinePOS."Line Type" := SaleLinePOS."Line Type"::"GL Payment";
        SaleLinePOS.Validate("No.", GLAccountNo);
        SaleLinePOS.Quantity := 1;
        SaleLinePOS."Amount Including VAT" := Amount;
        SaleLinePOS."Unit Price" := Amount;
        POSSaleLine.InsertLine(SaleLinePOS, false);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
    end;

    local procedure SetGLAccountTaxable(GLAccountNo: Code[20]; var VATPostingSetup: Record "VAT Posting Setup")
    var
        GLAccount: Record "G/L Account";
    begin
        CreateTaxableVATPostingSetup(VATPostingSetup);

        GLAccount.Get(GLAccountNo);
        GLAccount."Gen. Posting Type" := GLAccount."Gen. Posting Type"::Sale;
        GLAccount."VAT Bus. Posting Group" := _ItemVATBusPostingGroup;
        GLAccount."VAT Prod. Posting Group" := VATPostingSetup."VAT Prod. Posting Group";
        GLAccount.Modify();
        Commit();
    end;

    local procedure CreateTaxableVATPostingSetup(var VATPostingSetup: Record "VAT Posting Setup")
    var
        VATProductPostingGroup: Record "VAT Product Posting Group";
        LibraryERM: Codeunit "Library - ERM";
    begin
        LibraryERM.CreateVATProductPostingGroup(VATProductPostingGroup);
        LibraryERM.CreateVATPostingSetup(VATPostingSetup, _ItemVATBusPostingGroup, VATProductPostingGroup.Code);
        VATPostingSetup."VAT Calculation Type" := VATPostingSetup."VAT Calculation Type"::"Normal VAT";
        VATPostingSetup."VAT %" := 10;
        VATPostingSetup."VAT Identifier" := VATProductPostingGroup.Code;
        VATPostingSetup."Sales VAT Account" := LibraryERM.CreateGLAccountNo();
        VATPostingSetup.Modify();
    end;

    local procedure InsertATPOSPaymentMethodMap(POSPaymentMethodCode: Code[10])
    var
        ATPOSPaymentMethodMap: Record "NPR AT POS Payment Method Map";
    begin
        ATPOSPaymentMethodMap.Init();
        ATPOSPaymentMethodMap."POS Payment Method Code" := POSPaymentMethodCode;
        ATPOSPaymentMethodMap."AT Payment Type" := ATPOSPaymentMethodMap."AT Payment Type"::CASH;
        ATPOSPaymentMethodMap.Insert();
    end;

    local procedure InsertATVATPostingSetupMap(VATPostingSetup: Record "VAT Posting Setup"; ATVATRate: Enum "NPR AT VAT Rate")
    var
        ATVATPostingSetupMap: Record "NPR AT VAT Posting Setup Map";
    begin
        ATVATPostingSetupMap.Init();
        ATVATPostingSetupMap."VAT Bus. Posting Group" := VATPostingSetup."VAT Bus. Posting Group";
        ATVATPostingSetupMap."VAT Prod. Posting Group" := VATPostingSetup."VAT Prod. Posting Group";
        ATVATPostingSetupMap."VAT Identifier" := VATPostingSetup."VAT Identifier";
        ATVATPostingSetupMap."AT VAT Rate" := ATVATRate;
        ATVATPostingSetupMap.Insert();
        Commit();
    end;

    local procedure DoItemSale(): Integer
    var
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        SaleNotEndedAsExpectedErr: Label 'Sale not ended as expected.', Locked = true;
    begin
        POSMockLibrary.InitializePOSSessionAndStartSale(POSSession, POSUnit, Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(POSSession, Item."No.", 1);
        ATFiscalLibrary.SetSigned(true);
        BindSubscription(ATFiscalLibrary);
        if not POSMockLibrary.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, Item."Unit Price", '') then
            Error(SaleNotEndedAsExpectedErr);
        UnbindSubscription(ATFiscalLibrary);

        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();
        POSSession.ClearAll();
        Clear(POSSession);
        exit(POSEntry."Entry No.");
    end;

    local procedure InsertATPOSAuditLogAuxInfo(ThisATCashRegister: Record "NPR AT Cash Register"; ThisPOSUnit: Record "NPR POS Unit"; var ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info"; ReceiptType: Enum "NPR AT Receipt Type")
    var
        ATSCUToUse: Record "NPR AT SCU";
    begin
        ATPOSAuditLogAuxInfo.Init();
        ATPOSAuditLogAuxInfo."Audit Entry Type" := ATPOSAuditLogAuxInfo."Audit Entry Type"::"Control Transaction";
        ATPOSAuditLogAuxInfo."Entry Date" := Today();
        ATPOSAuditLogAuxInfo."POS Store Code" := ThisPOSUnit."POS Store Code";
        ATPOSAuditLogAuxInfo."POS Unit No." := ThisATCashRegister."POS Unit No.";
        ATPOSAuditLogAuxInfo."Receipt Type" := ReceiptType;
        ATSCUToUse.Get(ThisATCashRegister."AT SCU Code");
        ATPOSAuditLogAuxInfo."AT Organization Code" := ATSCUToUse."AT Organization Code";
        ATPOSAuditLogAuxInfo."AT SCU Code" := ATSCUToUse.Code;
        ATPOSAuditLogAuxInfo."AT SCU Id" := ATSCUToUse.SystemId;
        ATPOSAuditLogAuxInfo."AT Cash Register Id" := ThisATCashRegister.SystemId;
        ATPOSAuditLogAuxInfo."AT Cash Register Serial Number" := ThisATCashRegister."Serial Number";
        ATPOSAuditLogAuxInfo.Insert(true);
    end;

    local procedure InitializeData()
    var
        ATOrganization: Record "NPR AT Organization";
        ATSCU: Record "NPR AT SCU";
        POSAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        ReturnReason: Record "Return Reason";
        VATPostingSetup: Record "VAT Posting Setup";
        LibraryERM: Codeunit "Library - ERM";
        POSMasterDataLibrary: Codeunit "NPR Library - POS Master Data";
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
    begin
        if Initialized then begin
            // Clean any previous mock session
            POSSession.ClearAll();
            Clear(POSSession);
        end else begin
            POSMasterDataLibrary.CreatePOSSetup(POSSetup);
            POSMasterDataLibrary.CreateDefaultVoucherType(_VoucherType, false);
            POSMasterDataLibrary.CreateDefaultPostingSetup(POSPostingProfile);
            POSPostingProfile."POS Period Register No. Series" := '';
            POSPostingProfile.Modify();
            POSMasterDataLibrary.CreatePOSStore(POSStore, POSPostingProfile.Code);
            POSMasterDataLibrary.CreatePOSUnit(POSUnit, POSStore.Code, POSPostingProfile.Code);
            POSMasterDataLibrary.CreatePOSPaymentMethod(POSPaymentMethod, POSPaymentMethod."Processing Type"::CASH, '', false);
            POSMasterDataLibrary.CreateItemForPOSSaleUsage(Item, POSUnit, POSStore);
            CreateSalesperson();

            LibraryERM.CreateReturnReasonCode(ReturnReason);
            Item."Unit Price" := 10;
            Item.Modify();

            VATPostingSetup.SetRange("VAT Prod. Posting Group", Item."VAT Prod. Posting Group");
            VATPostingSetup.SetRange("VAT Bus. Posting Group", POSPostingProfile."VAT Bus. Posting Group");
            VATPostingSetup.SetFilter("VAT %", '<>%1', 0);
            VATPostingSetup.FindFirst();
            _ItemVATBusPostingGroup := VATPostingSetup."VAT Bus. Posting Group";
            ATFiscalLibrary.CreateAuditProfileAndATSetups(POSAuditProfile, VATPostingSetup, POSUnit);
            CreateATOrganization(ATOrganization);
            CreateATSCU(ATSCU, ATOrganization.Code);
            CreateATCashRegister(ATCashRegister, POSUnit."No.", ATSCU.Code);

            Initialized := true;
        end;

        POSAuditLog.DeleteAll(true); // Clean between tests
        Commit();
    end;

    local procedure CreateSalesperson()
    begin
        if not Salesperson.Get('1') then begin
            Salesperson.Init();
            Salesperson.Validate(Code, '1');
            Salesperson.Validate(Name, 'Test');
            Salesperson.Insert();
        end;
        Salesperson."NPR Register Password" := '1';
        Salesperson.Modify();
    end;

    local procedure CreateATOrganization(var ThisATOrganization: Record "NPR AT Organization")
    var
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
    begin
        ATFiscalLibrary.CreateATOrganization(ThisATOrganization);
        ATFiscalLibrary.AuthenticateATOrganizaiton(ThisATOrganization);
    end;

    local procedure CreateATSCU(var ThisATSCU: Record "NPR AT SCU"; ATOrganizationCode: Code[20])
    var
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
    begin
        ATFiscalLibrary.CreateATSCU(ThisATSCU);
        ATFiscalLibrary.InitializeATSCU(ThisATSCU, ATOrganizationCode);
    end;

    local procedure CreateATCashRegister(var ThisATCashRegister: Record "NPR AT Cash Register"; POSUnitNo: Code[10]; ATSCUCode: Code[20])
    var
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
    begin
        ATFiscalLibrary.CreateATCashRegister(ThisATCashRegister, POSUnitNo);
        ATFiscalLibrary.InitializeATCashRegister(ThisATCashRegister, ATSCUCode);
    end;
}