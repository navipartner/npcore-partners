codeunit 85660 "NPR NO Regen. Signature Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LastMessage: Text;
        _ForeignAuditHandlerTok: Label 'TEST_FOREIGN', Locked = true;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsForeignAuditRecords()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] Regenerating NO signatures must not delete the sale-end audit records of POS units that use another country's audit handler.

        // [GIVEN] A NO POS unit and a POS unit with another audit handler, each with a logged sale end
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);

        // [WHEN] NO signatures are regenerated
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The foreign sale-end audit record still exists
        _Assert.IsTrue(ForeignAuditLog.Get(ForeignAuditLog."Entry No."), 'The sale-end audit record of a POS unit with another audit handler must not be deleted.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationDoesNotRecreateForeignSales()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] Regenerating NO signatures must not add audit records for sales of POS units that use another country's audit handler.

        // [GIVEN] A NO POS unit and a POS unit with another audit handler, each with a logged sale end
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);

        // [WHEN] NO signatures are regenerated
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The foreign sale still has only its original audit record
        POSAuditLog.SetRange("Acted on POS Entry No.", ForeignAuditLog."Acted on POS Entry No.");
        _Assert.AreEqual(1, POSAuditLog.Count(), 'Regeneration must not create audit records for a sale of a POS unit with another audit handler.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationResignsNorwegianSales()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] Scoping regeneration to NO must still replace and re-sign the sale-end audit records of NO POS units.

        // [GIVEN] A NO POS unit and a POS unit with another audit handler, each with a logged sale end
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);

        // [WHEN] NO signatures are regenerated
        _LastMessage := '';
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The user is told the signatures were recreated
        _Assert.ExpectedMessage(RecreatedMsgTxt(), _LastMessage);

        // [THEN] The original NO record is replaced by one new signed sale-end record
        _Assert.IsFalse(NOAuditLog.Get(NOAuditLog."Entry No."), 'The original NO sale-end audit record must be replaced.');
        POSAuditLog.SetRange("Acted on POS Entry No.", NOAuditLog."Acted on POS Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        _Assert.AreEqual(1, POSAuditLog.Count(), 'The NO sale must have exactly one regenerated sale-end audit record.');
        POSAuditLog.SetAutoCalcFields("Electronic Signature");
        POSAuditLog.FindFirst();
        _Assert.IsTrue(POSAuditLog."Electronic Signature".HasValue(), 'The regenerated NO sale-end audit record must be signed.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsSalesOfNOUnitWithAuditLogOff()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        OtherNOAuditLog: Record "NPR POS Audit Log";
        OtherForeignAuditLog: Record "NPR POS Audit Log";
        NOPOSUnit: Record "NPR POS Unit";
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        // [SCENARIO] Regeneration cannot recreate records for a NO POS unit whose audit log is switched off, so it must not delete that unit's signed records either.

        // [GIVEN] A NO POS unit with a logged sale end, whose audit log is switched off afterwards
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);
        NOPOSUnit.Get(NOAuditLog."Acted on POS Unit No.");
        POSAuditProfile.Get(NOPOSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();

        // [GIVEN] Another NO POS unit with the audit log switched on, so the regeneration has a unit to process
        CreateNOAndForeignSaleEnds(OtherNOAuditLog, OtherForeignAuditLog);

        // [WHEN] NO signatures are regenerated
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The NO sale-end audit record still exists
        _Assert.IsTrue(NOAuditLog.Get(NOAuditLog."Entry No."), 'The sale-end audit record of a NO POS unit with the audit log switched off must not be deleted.');

        // [THEN] The other NO POS unit, whose audit log is on, is regenerated
        _Assert.IsFalse(OtherNOAuditLog.Get(OtherNOAuditLog."Entry No."), 'The sale-end audit record of the enabled NO POS unit must be regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationFailsWhenNOUnitsHaveNoSales()
    var
        NOPOSUnit: Record "NPR POS Unit";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] When the NO POS units that can be processed have no sales, nothing is re-signed, so the user must be told so instead of being shown a count of regenerated POS units.

        // [GIVEN] The audit log switched off on every NO audit profile left over from earlier tests
        POSAuditProfile.SetRange("Audit Handler", NOAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [GIVEN] A NO POS unit with the audit log switched on and no sales
        _LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        _LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        _LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        _LibraryPOSMasterData.CreatePOSUnit(NOPOSUnit, POSStore.Code, POSPostingProfile.Code);
        SetAuditHandler(NOPOSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        SetNOSigningCertificate();

        // [WHEN] NO signatures are regenerated
        asserterror Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The user is told no signatures were recreated because there are no direct sales to re-sign
        _Assert.ExpectedErrorCode('Dialog');
        _Assert.ExpectedError(NothingRecreatedErrTxt());
        _Assert.ExpectedError(NoSalesToRecreateErrTxt());
        _Assert.IsFalse(GetLastErrorText().Contains(SignedByAnotherHandlerErrTxt()), 'A POS unit without sales must not be reported as signed by another audit handler.');

        // [THEN] The error names the audit profile fields by their captions
        _Assert.ExpectedError(POSAuditProfile.FieldCaption("Audit Handler"));
        _Assert.ExpectedError(POSAuditProfile.FieldCaption("Audit Log Enabled"));
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationFailsWhenNoNOUnitHasAuditLogOn()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] When no NO POS unit can be processed, the user must be told so, instead of the run looking like a successful regeneration.

        // [GIVEN] A NO POS unit with a logged sale end, and the audit log switched off on every NO audit profile
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);
        POSAuditProfile.SetRange("Audit Handler", NOAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [WHEN] NO signatures are regenerated
        asserterror Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The user is told no signatures were recreated
        _Assert.ExpectedErrorCode('Dialog');
        _Assert.ExpectedError(NothingRecreatedErrTxt());

        // [THEN] The error is the one about missing audit setup, which is the only one that names the audit profile table
        _Assert.ExpectedError(POSAuditProfile.TableCaption());
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationResignsEveryQualifyingNOUnit()
    var
        FirstNOAuditLog: Record "NPR POS Audit Log";
        SecondNOAuditLog: Record "NPR POS Audit Log";
        FirstForeignAuditLog: Record "NPR POS Audit Log";
        SecondForeignAuditLog: Record "NPR POS Audit Log";
        ExtraNOAuditLog: Record "NPR POS Audit Log";
        FirstNOPOSUnit: Record "NPR POS Unit";
        POSAuditProfile: Record "NPR POS Audit Profile";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] Every NO POS unit that can be processed must be regenerated, not only the first one found.

        // [GIVEN] The audit log switched off on every NO audit profile left over from earlier tests
        POSAuditProfile.SetRange("Audit Handler", NOAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [GIVEN] Exactly two enabled NO POS units, each with a logged sale end
        CreateNOAndForeignSaleEnds(FirstNOAuditLog, FirstForeignAuditLog);
        CreateNOAndForeignSaleEnds(SecondNOAuditLog, SecondForeignAuditLog);

        // [GIVEN] A second sale on the first NO POS unit, so the count of POS units differs from the count of sales
        FirstNOPOSUnit.Get(FirstNOAuditLog."Acted on POS Unit No.");
        LogSaleEnd(FirstNOPOSUnit, 'NOREGEN-2', ExtraNOAuditLog);

        // [WHEN] NO signatures are regenerated
        _LastMessage := '';
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] Both NO POS units are regenerated and the user is told two units were processed
        _Assert.IsFalse(FirstNOAuditLog.Get(FirstNOAuditLog."Entry No."), 'The sale-end audit record of the first NO POS unit must be regenerated.');
        _Assert.IsFalse(SecondNOAuditLog.Get(SecondNOAuditLog."Entry No."), 'The sale-end audit record of the second NO POS unit must be regenerated.');
        _Assert.AreEqual(StrSubstNo('%1 %2', RecreatedMsgTxt(), 2), _LastMessage, 'The user must be told that two NO POS units were regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsSaleEndOfDeletedPOSEntry()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        SecondNOAuditLog: Record "NPR POS Audit Log";
        NOPOSUnit: Record "NPR POS Unit";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] A signed sale-end record whose POS entry no longer exists (for example purged by a retention policy) cannot be recreated, so regeneration must not delete it.

        // [GIVEN] A NO POS unit with two logged sale ends
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);
        NOPOSUnit.Get(NOAuditLog."Acted on POS Unit No.");
        LogSaleEnd(NOPOSUnit, 'NOREGEN-2', SecondNOAuditLog);

        // [GIVEN] The POS entry of the first sale is deleted
        POSEntry.Get(NOAuditLog."Acted on POS Entry No.");
        POSEntry.Delete();

        // [WHEN] NO signatures are regenerated
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The sale-end record of the deleted POS entry still exists
        _Assert.IsTrue(NOAuditLog.Get(NOAuditLog."Entry No."), 'The sale-end audit record of a deleted POS entry must not be deleted, because it cannot be recreated.');

        // [THEN] The sale that still exists is regenerated
        _Assert.IsFalse(SecondNOAuditLog.Get(SecondNOAuditLog."Entry No."), 'The sale-end audit record of an existing NO sale must be regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsSaleEndSignedByAnotherHandler()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        SecondNOAuditLog: Record "NPR POS Audit Log";
        NOPOSUnit: Record "NPR POS Unit";
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] A POS unit that moved to the NO audit handler keeps the sale-end records that another handler signed before the move; NO must not delete or re-sign them.

        // [GIVEN] A NO POS unit with two logged sale ends, the first one signed by another audit handler
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);
        NOPOSUnit.Get(NOAuditLog."Acted on POS Unit No.");
        LogSaleEnd(NOPOSUnit, 'NOREGEN-2', SecondNOAuditLog);
        NOAuditLog."External Implementation" := _ForeignAuditHandlerTok;
        NOAuditLog.Modify();

        // [WHEN] NO signatures are regenerated
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The sale-end record signed by the other handler still exists, and its sale got no NO sale-end record
        _Assert.IsTrue(NOAuditLog.Get(NOAuditLog."Entry No."), 'A sale-end audit record signed by another audit handler must not be deleted.');
        POSAuditLog.SetRange("Acted on POS Entry No.", NOAuditLog."Acted on POS Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        _Assert.AreEqual(1, POSAuditLog.Count(), 'A sale signed by another audit handler must not be re-signed by NO.');

        // [THEN] The NO-signed sale is regenerated
        _Assert.IsFalse(SecondNOAuditLog.Get(SecondNOAuditLog."Entry No."), 'The sale-end audit record of a NO-signed sale must be regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationResignsUnsignedSaleEnd()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] A sale-end record that no audit handler signed, for example one logged before the POS unit moved to the NO audit handler, must be replaced by a NO-signed one.

        // [GIVEN] A NO POS unit whose logged sale end has no external implementation
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);
        NOAuditLog."External Implementation" := '';
        NOAuditLog.Modify();

        // [WHEN] NO signatures are regenerated
        Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The unsigned sale-end record is gone and the sale has exactly one NO-signed sale-end record
        _Assert.IsFalse(NOAuditLog.Get(NOAuditLog."Entry No."), 'An unsigned sale-end audit record of a NO sale must be regenerated.');
        POSAuditLog.SetRange("Acted on POS Entry No.", NOAuditLog."Acted on POS Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        _Assert.AreEqual(1, POSAuditLog.Count(), 'The sale must have exactly one sale-end audit record after regeneration.');
        POSAuditLog.FindFirst();
        _Assert.AreEqual(NOAuditMgt.HandlerCode(), POSAuditLog."External Implementation", 'The regenerated sale-end audit record must be signed by NO.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationFailsWhenNOSalesAreSignedByAnotherHandler()
    var
        NOAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        // [SCENARIO] When every sale of the NO POS units that can be processed is signed by another audit handler, nothing is re-signed, and the error must give that reason instead of claiming there are no direct sales.

        // [GIVEN] The audit log switched off on every NO audit profile left over from earlier tests
        POSAuditProfile.SetRange("Audit Handler", NOAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [GIVEN] A NO POS unit whose only sale is signed by another audit handler
        CreateNOAndForeignSaleEnds(NOAuditLog, ForeignAuditLog);
        NOAuditLog."External Implementation" := _ForeignAuditHandlerTok;
        NOAuditLog.Modify();

        // [WHEN] NO signatures are regenerated
        asserterror Codeunit.Run(Codeunit::"NPR NO Re-gen. Audit Signat.");

        // [THEN] The user is told no signatures were recreated because the sales are signed by another audit handler
        _Assert.ExpectedErrorCode('Dialog');
        _Assert.ExpectedError(NothingRecreatedErrTxt());
        _Assert.ExpectedError(SignedByAnotherHandlerErrTxt());
    end;

    local procedure CreateNOAndForeignSaleEnds(var NOAuditLog: Record "NPR POS Audit Log"; var ForeignAuditLog: Record "NPR POS Audit Log")
    var
        NOPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        POSSession: Codeunit "NPR POS Session";
    begin
        // An earlier POS test codeunit can leave its POS session open, and the audit log would then read that session's POS unit.
        POSSession.ClearAll();
        Clear(POSSession);

        _LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        _LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        _LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        _LibraryPOSMasterData.CreatePOSUnit(NOPOSUnit, POSStore.Code, POSPostingProfile.Code);
        _LibraryPOSMasterData.CreatePOSUnit(ForeignPOSUnit, POSStore.Code, POSPostingProfile.Code);
        SetAuditHandler(NOPOSUnit, CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        SetAuditHandler(ForeignPOSUnit, _ForeignAuditHandlerTok);
        SetNOSigningCertificate();

        LogSaleEnd(NOPOSUnit, 'NOREGEN-1', NOAuditLog);
        LogSaleEnd(ForeignPOSUnit, 'FOREIGN-1', ForeignAuditLog);
    end;

    local procedure SetAuditHandler(POSUnit: Record "NPR POS Unit"; AuditHandler: Code[20])
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Handler" := AuditHandler;
        POSAuditProfile."Audit Log Enabled" := true;
        POSAuditProfile.Modify();
    end;

    local procedure SetNOSigningCertificate()
    var
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        LibraryDKFiscal: Codeunit "NPR Library DK Fiscal";
        OutStr: OutStream;
    begin
        // NO signing only needs a PFX with an RSA key, so reuse the DK test certificate instead of embedding another one.
        if not NOFiscalizationSetup.Get() then begin
            NOFiscalizationSetup.Init();
            NOFiscalizationSetup.Insert();
        end;
        NOFiscalizationSetup."Enable NO Fiscal" := true;
        NOFiscalizationSetup."Signing Certificate".CreateOutStream(OutStr, TextEncoding::UTF8);
        OutStr.Write(LibraryDKFiscal.GetRSA3072TestCert());
        NOFiscalizationSetup."Signing Certificate Password" := LibraryDKFiscal.GetTestCertPassword();
        NOFiscalizationSetup."Signing Certificate Thumbprint" := CopyStr(LibraryDKFiscal.GetRSA3072TestCertThumbprint(), 1, MaxStrLen(NOFiscalizationSetup."Signing Certificate Thumbprint"));
        NOFiscalizationSetup.Modify();
    end;

    local procedure LogSaleEnd(POSUnit: Record "NPR POS Unit"; FiscalNo: Code[20]; var POSAuditLog: Record "NPR POS Audit Log")
    var
        POSEntry: Record "NPR POS Entry";
        POSAuditLogMgt: Codeunit "NPR POS Audit Log Mgt.";
    begin
        // No library helper creates a finished fiscal POS entry without running a full POS sale.
        POSEntry.Init();
        POSEntry."POS Store Code" := POSUnit."POS Store Code";
        POSEntry."POS Unit No." := POSUnit."No.";
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Direct Sale";
        POSEntry."Entry Date" := WorkDate();
        POSEntry."Starting Time" := 120000T;
        POSEntry."Fiscal No." := FiscalNo;
        POSEntry."Salesperson Code" := 'NOREGEN';
        POSEntry."Amount Incl. Tax" := 125;
        POSEntry."Amount Excl. Tax" := 100;
        POSEntry."Post Item Entry Status" := POSEntry."Post Item Entry Status"::"Not To Be Posted";
        POSEntry.Insert();

        POSAuditLogMgt.CreateEntryExtended(POSEntry.RecordId(), POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", POSUnit."No.", '', '');

        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        POSAuditLog.FindFirst();
    end;

    local procedure RecreatedMsgTxt(): Text
    begin
        exit('Number of POS units with recreated signatures:');
    end;

    local procedure NothingRecreatedErrTxt(): Text
    begin
        exit('No signatures were recreated.');
    end;

    local procedure NoSalesToRecreateErrTxt(): Text
    begin
        exit('Direct Sale');
    end;

    local procedure SignedByAnotherHandlerErrTxt(): Text
    begin
        exit('is already signed by another audit handler');
    end;

    [MessageHandler]
    procedure RecreatedMessageHandler(Message: Text[1024])
    begin
        _LastMessage := Message;
    end;

    [StrMenuHandler]
    procedure RecreateStrMenuHandler(Options: Text[1024]; var Choice: Integer; Instruction: Text[1024])
    begin
        // Option 1 is "Recreate all transactions for signing".
        Choice := 1;
    end;
}
