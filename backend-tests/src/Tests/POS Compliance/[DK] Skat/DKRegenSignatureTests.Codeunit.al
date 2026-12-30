codeunit 85659 "NPR DK Regen. Signature Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _LibraryDKFiscal: Codeunit "NPR Library DK Fiscal";
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LastMessage: Text;
        _ForeignAuditHandlerTok: Label 'TEST_FOREIGN', Locked = true;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsForeignAuditRecords()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] Regenerating DK signatures must not delete the sale-end audit records of POS units that use another country's audit handler.

        // [GIVEN] A DK POS unit and a POS unit with another audit handler, each with a logged sale end
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The foreign sale-end audit record still exists
        _Assert.IsTrue(ForeignAuditLog.Get(ForeignAuditLog."Entry No."), 'The sale-end audit record of a POS unit with another audit handler must not be deleted.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationDoesNotRecreateForeignSales()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] Regenerating DK signatures must not add audit records for sales of POS units that use another country's audit handler.

        // [GIVEN] A DK POS unit and a POS unit with another audit handler, each with a logged sale end
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The foreign sale still has only its original audit record
        POSAuditLog.SetRange("Acted on POS Entry No.", ForeignAuditLog."Acted on POS Entry No.");
        _Assert.AreEqual(1, POSAuditLog.Count(), 'Regeneration must not create audit records for a sale of a POS unit with another audit handler.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationResignsDanishSales()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] Scoping regeneration to DK must still replace and re-sign the sale-end audit records of DK POS units.

        // [GIVEN] A DK POS unit and a POS unit with another audit handler, each with a logged sale end
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);

        // [WHEN] DK signatures are regenerated
        _LastMessage := '';
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The user is told the signatures were recreated
        _Assert.ExpectedMessage(RecreatedMsgTxt(), _LastMessage);

        // [THEN] The original DK record is replaced by one new signed sale-end record
        _Assert.IsFalse(DKAuditLog.Get(DKAuditLog."Entry No."), 'The original DK sale-end audit record must be replaced.');
        POSAuditLog.SetRange("Acted on POS Entry No.", DKAuditLog."Acted on POS Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        _Assert.AreEqual(1, POSAuditLog.Count(), 'The DK sale must have exactly one regenerated sale-end audit record.');
        POSAuditLog.SetAutoCalcFields("Electronic Signature");
        POSAuditLog.FindFirst();
        _Assert.IsTrue(POSAuditLog."Electronic Signature".HasValue(), 'The regenerated DK sale-end audit record must be signed.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationSignsTheDateAndTimeOfTheSale()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        InStr: InStream;
        SignedValue: Text;
    begin
        // [SCENARIO] COM-1676: a regenerated signature must cover the date and time of the original sale, which SAF-T exports, and not the moment of the regeneration.

        // [GIVEN] A DK sale made on an earlier date
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        POSEntry.Get(DKAuditLog."Acted on POS Entry No.");
        POSEntry."Entry Date" := DMY2Date(5, 3, 2025);
        POSEntry."Starting Time" := 090807T;
        POSEntry.Modify();

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The new signature covers the date and time of the sale
        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        POSAuditLog.SetAutoCalcFields("Signature Base Value");
        POSAuditLog.FindFirst();
        POSAuditLog."Signature Base Value".CreateInStream(InStr, TextEncoding::UTF8);
        InStr.ReadText(SignedValue);
        _Assert.AreEqual('2025-03-05', SignedValue.Split(';').Get(2), 'The regenerated signature must cover the date of the sale.');
        _Assert.AreEqual('09:08:07', SignedValue.Split(';').Get(3), 'The regenerated signature must cover the time of the sale.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsSalesOfDKUnitWithAuditLogOff()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        OtherDKPOSUnit: Record "NPR POS Unit";
        OtherForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        OtherDKAuditLog: Record "NPR POS Audit Log";
        OtherForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        // [SCENARIO] Regeneration cannot recreate records for a DK POS unit whose audit log is switched off, so it must not delete that unit's signed records either.

        // [GIVEN] A DK POS unit with a logged sale end, whose audit log is switched off afterwards
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        POSAuditProfile.Get(DKPOSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();

        // [GIVEN] Another DK POS unit with the audit log switched on, so the regeneration has a unit to process
        CreateDKAndForeignSaleEnds(OtherDKPOSUnit, OtherForeignPOSUnit, OtherDKAuditLog, OtherForeignAuditLog);

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The DK sale-end audit record still exists
        _Assert.IsTrue(DKAuditLog.Get(DKAuditLog."Entry No."), 'The sale-end audit record of a DK POS unit with the audit log switched off must not be deleted.');

        // [THEN] The other DK POS unit, whose audit log is on, is regenerated
        _Assert.IsFalse(OtherDKAuditLog.Get(OtherDKAuditLog."Entry No."), 'The sale-end audit record of the enabled DK POS unit must be regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationFailsWhenDKUnitsHaveNoSales()
    var
        DKPOSUnit: Record "NPR POS Unit";
        POSAuditProfile: Record "NPR POS Audit Profile";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] When the DK POS units that can be processed have no sales, nothing is re-signed, so the user must be told so instead of being shown a count of regenerated POS units.

        // [GIVEN] The audit log switched off on every DK audit profile left over from earlier tests
        POSAuditProfile.SetRange("Audit Handler", DKAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [GIVEN] A DK POS unit with the audit log switched on and no sales
        _LibraryDKFiscal.CreateDKAuditSetup(DKPOSUnit);

        // [WHEN] DK signatures are regenerated
        asserterror Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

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
    procedure RegenerationFailsWhenNoDKUnitHasAuditLogOn()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] When no DK POS unit can be processed, the user must be told so, instead of the run looking like a successful regeneration.

        // [GIVEN] A DK POS unit with a logged sale end, and the audit log switched off on every DK audit profile
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        POSAuditProfile.SetRange("Audit Handler", DKAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [WHEN] DK signatures are regenerated
        asserterror Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The user is told no signatures were recreated
        _Assert.ExpectedErrorCode('Dialog');
        _Assert.ExpectedError(NothingRecreatedErrTxt());

        // [THEN] The error is the one about missing audit setup, which is the only one that names the audit profile table
        _Assert.ExpectedError(POSAuditProfile.TableCaption());
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationResignsEveryQualifyingDKUnit()
    var
        FirstDKPOSUnit: Record "NPR POS Unit";
        SecondDKPOSUnit: Record "NPR POS Unit";
        FirstForeignPOSUnit: Record "NPR POS Unit";
        SecondForeignPOSUnit: Record "NPR POS Unit";
        FirstDKAuditLog: Record "NPR POS Audit Log";
        SecondDKAuditLog: Record "NPR POS Audit Log";
        FirstForeignAuditLog: Record "NPR POS Audit Log";
        SecondForeignAuditLog: Record "NPR POS Audit Log";
        ExtraDKAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] Every DK POS unit that can be processed must be regenerated, not only the first one found.

        // [GIVEN] The audit log switched off on every DK audit profile left over from earlier tests
        POSAuditProfile.SetRange("Audit Handler", DKAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [GIVEN] Exactly two enabled DK POS units, each with a logged sale end
        CreateDKAndForeignSaleEnds(FirstDKPOSUnit, FirstForeignPOSUnit, FirstDKAuditLog, FirstForeignAuditLog);
        CreateDKAndForeignSaleEnds(SecondDKPOSUnit, SecondForeignPOSUnit, SecondDKAuditLog, SecondForeignAuditLog);

        // [GIVEN] A second sale on the first DK POS unit, so the count of POS units differs from the count of sales
        LogSaleEnd(FirstDKPOSUnit, 'DKREGEN-2', ExtraDKAuditLog);

        // [WHEN] DK signatures are regenerated
        _LastMessage := '';
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] Both DK POS units are regenerated and the user is told two units were processed
        _Assert.IsFalse(FirstDKAuditLog.Get(FirstDKAuditLog."Entry No."), 'The sale-end audit record of the first DK POS unit must be regenerated.');
        _Assert.IsFalse(SecondDKAuditLog.Get(SecondDKAuditLog."Entry No."), 'The sale-end audit record of the second DK POS unit must be regenerated.');
        _Assert.AreEqual(StrSubstNo('%1 %2', RecreatedMsgTxt(), 2), _LastMessage, 'The user must be told that two DK POS units were regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsSaleEndOfDeletedPOSEntry()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        SecondDKAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] A signed sale-end record whose POS entry no longer exists (for example purged by a retention policy) cannot be recreated, so regeneration must not delete it.

        // [GIVEN] A DK POS unit with two logged sale ends
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        LogSaleEnd(DKPOSUnit, 'DKREGEN-2', SecondDKAuditLog);

        // [GIVEN] The POS entry of the first sale is deleted
        POSEntry.Get(DKAuditLog."Acted on POS Entry No.");
        POSEntry.Delete();

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The sale-end record of the deleted POS entry still exists
        _Assert.IsTrue(DKAuditLog.Get(DKAuditLog."Entry No."), 'The sale-end audit record of a deleted POS entry must not be deleted, because it cannot be recreated.');

        // [THEN] The sale that still exists is regenerated
        _Assert.IsFalse(SecondDKAuditLog.Get(SecondDKAuditLog."Entry No."), 'The sale-end audit record of an existing DK sale must be regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationKeepsSaleEndSignedByAnotherHandler()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        SecondDKAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        // [SCENARIO] A POS unit that moved to the DK audit handler keeps the sale-end records that another handler signed before the move; DK must not delete or re-sign them.

        // [GIVEN] A DK POS unit with two logged sale ends, the first one signed by another audit handler
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        LogSaleEnd(DKPOSUnit, 'DKREGEN-2', SecondDKAuditLog);
        DKAuditLog."External Implementation" := _ForeignAuditHandlerTok;
        DKAuditLog.Modify();

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The sale-end record signed by the other handler still exists, and its sale got no DK sale-end record
        _Assert.IsTrue(DKAuditLog.Get(DKAuditLog."Entry No."), 'A sale-end audit record signed by another audit handler must not be deleted.');
        POSAuditLog.SetRange("Acted on POS Entry No.", DKAuditLog."Acted on POS Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        _Assert.AreEqual(1, POSAuditLog.Count(), 'A sale signed by another audit handler must not be re-signed by DK.');

        // [THEN] The DK-signed sale is regenerated
        _Assert.IsFalse(SecondDKAuditLog.Get(SecondDKAuditLog."Entry No."), 'The sale-end audit record of a DK-signed sale must be regenerated.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler,RecreatedMessageHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationResignsUnsignedSaleEnd()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditLog: Record "NPR POS Audit Log";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] A sale-end record that no audit handler signed, for example one logged before the POS unit moved to the DK audit handler, must be replaced by a DK-signed one.

        // [GIVEN] A DK POS unit whose logged sale end has no external implementation
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        DKAuditLog."External Implementation" := '';
        DKAuditLog.Modify();

        // [WHEN] DK signatures are regenerated
        Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The unsigned sale-end record is gone and the sale has exactly one DK-signed sale-end record
        _Assert.IsFalse(DKAuditLog.Get(DKAuditLog."Entry No."), 'An unsigned sale-end audit record of a DK sale must be regenerated.');
        POSAuditLog.SetRange("Acted on POS Entry No.", DKAuditLog."Acted on POS Entry No.");
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        _Assert.AreEqual(1, POSAuditLog.Count(), 'The sale must have exactly one sale-end audit record after regeneration.');
        POSAuditLog.FindFirst();
        _Assert.AreEqual(DKAuditMgt.HandlerCode(), POSAuditLog."External Implementation", 'The regenerated sale-end audit record must be signed by DK.');
    end;

    [Test]
    [HandlerFunctions('RecreateStrMenuHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RegenerationFailsWhenDKSalesAreSignedByAnotherHandler()
    var
        DKPOSUnit: Record "NPR POS Unit";
        ForeignPOSUnit: Record "NPR POS Unit";
        DKAuditLog: Record "NPR POS Audit Log";
        ForeignAuditLog: Record "NPR POS Audit Log";
        POSAuditProfile: Record "NPR POS Audit Profile";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
    begin
        // [SCENARIO] When every sale of the DK POS units that can be processed is signed by another audit handler, nothing is re-signed, and the error must give that reason instead of claiming there are no direct sales.

        // [GIVEN] The audit log switched off on every DK audit profile left over from earlier tests
        POSAuditProfile.SetRange("Audit Handler", DKAuditMgt.HandlerCode());
        POSAuditProfile.ModifyAll("Audit Log Enabled", false);

        // [GIVEN] A DK POS unit whose only sale is signed by another audit handler
        CreateDKAndForeignSaleEnds(DKPOSUnit, ForeignPOSUnit, DKAuditLog, ForeignAuditLog);
        DKAuditLog."External Implementation" := _ForeignAuditHandlerTok;
        DKAuditLog.Modify();

        // [WHEN] DK signatures are regenerated
        asserterror Codeunit.Run(Codeunit::"NPR DK Re-gen. Audit Signat.");

        // [THEN] The user is told no signatures were recreated because the sales are signed by another audit handler
        _Assert.ExpectedErrorCode('Dialog');
        _Assert.ExpectedError(NothingRecreatedErrTxt());
        _Assert.ExpectedError(SignedByAnotherHandlerErrTxt());
    end;

    local procedure CreateDKAndForeignSaleEnds(var DKPOSUnit: Record "NPR POS Unit"; var ForeignPOSUnit: Record "NPR POS Unit"; var DKAuditLog: Record "NPR POS Audit Log"; var ForeignAuditLog: Record "NPR POS Audit Log")
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSStore: Record "NPR POS Store";
        POSSession: Codeunit "NPR POS Session";
    begin
        // An earlier POS test codeunit can leave its POS session open, and the audit log would then read that session's POS unit.
        POSSession.ClearAll();
        Clear(POSSession);

        _LibraryDKFiscal.CreateDKAuditSetup(DKPOSUnit);

        POSStore.Get(DKPOSUnit."POS Store Code");
        _LibraryPOSMasterData.CreatePOSUnit(ForeignPOSUnit, POSStore.Code, POSStore."POS Posting Profile");
        POSAuditProfile.Get(ForeignPOSUnit."POS Audit Profile");
        POSAuditProfile."Audit Handler" := _ForeignAuditHandlerTok;
        POSAuditProfile."Audit Log Enabled" := true;
        POSAuditProfile.Modify();

        LogSaleEnd(DKPOSUnit, 'DKREGEN-1', DKAuditLog);
        LogSaleEnd(ForeignPOSUnit, 'FOREIGN-1', ForeignAuditLog);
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
        POSEntry."Salesperson Code" := 'DKREGEN';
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
