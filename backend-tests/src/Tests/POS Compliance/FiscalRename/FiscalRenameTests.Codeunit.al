codeunit 85768 "NPR Fiscal Rename Tests"
{
    Subtype = Test;

    var
        _POSPostingProfile: Record "NPR POS Posting Profile";
        _Assert: Codeunit Assert;
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LibraryUtility: Codeunit "Library - Utility";
        _Initialized: Boolean;
        _LastEntryNo: Integer;
        _CreatedAtFiskalyErr: Label 'You cannot rename %1 %2 since there is at least one related %3 created at Fiskaly and it can cause data discrepancy.', Locked = true;
        _DiscrepancyErr: Label 'You cannot rename %1 %2 since there is at least one related %3 record and it can cause data discrepancy.', Locked = true;
        _RelatedRecordErr: Label 'You cannot rename %1 %2 since there is related %3 record and it can cause data discrepancy since it is being used for fiscalization.', Locked = true;
        _UsedForFiscalizationErr: Label 'You cannot rename %1 %2 since there is at least one related %3 record and it can cause data discrepancy since it is being used for fiscalization.', Locked = true;
        _UsedForSealErr: Label 'You cannot rename %1 %2 since there is at least one related %3 record and it can cause data discrepancy since it is being used for calculating the seal.', Locked = true;
        _UsedForSignatureErr: Label 'You cannot rename %1 %2 since there is at least one related %3 record and it can cause data discrepancy since it is being used for digital signature.', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ATHistoryBlocksRenameAfterProfileChange()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] AT fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateATHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForFiscalizationErr, POSUnit.TableCaption(), POSUnit."No.", ATPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ATHistoryBlocksRenameWithoutProfileAndPermission()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] AT fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateATHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForFiscalizationErr, POSUnit.TableCaption(), POSUnit."No.", ATPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BEHistoryBlocksRenameAfterProfileChange()
    var
        BEPOSAuditLogAuxInfo: Record "NPR BE POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] BE fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateBEHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", BEPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BEHistoryBlocksRenameWithoutProfileAndPermission()
    var
        BEPOSAuditLogAuxInfo: Record "NPR BE POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] BE fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateBEHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", BEPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BGSISHistoryBlocksRenameAfterProfileChange()
    var
        BGSISPOSAuditLogAux: Record "NPR BG SIS POS Audit Log Aux.";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] BG SIS fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateBGSISHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", BGSISPOSAuditLogAux.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BGSISHistoryBlocksRenameWithoutProfileAndPermission()
    var
        BGSISPOSAuditLogAux: Record "NPR BG SIS POS Audit Log Aux.";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] BG SIS fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateBGSISHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", BGSISPOSAuditLogAux.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CROHistoryBlocksRenameAfterProfileChange()
    var
        CROPOSAudLogAuxInfo: Record "NPR CRO POS Aud. Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] CRO fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateCROHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", CROPOSAudLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CROHistoryBlocksRenameWithoutProfileAndPermission()
    var
        CROPOSAudLogAuxInfo: Record "NPR CRO POS Aud. Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] CRO fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateCROHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", CROPOSAudLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DEClientBlocksRenameAfterProfileChange()
    var
        DEPOSUnitAuxInfo: Record "NPR DE POS Unit Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] A DE fiskaly client blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDEClient(POSUnit."No.");

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_RelatedRecordErr, POSUnit.TableCaption(), POSUnit."No.", DEPOSUnitAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DEClientBlocksRenameWithoutProfileAndPermission()
    var
        DEPOSUnitAuxInfo: Record "NPR DE POS Unit Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] A DE fiskaly client blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDEClient(POSUnit."No.");

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_RelatedRecordErr, POSUnit.TableCaption(), POSUnit."No.", DEPOSUnitAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DKHistoryBlocksRenameAfterProfileChange()
    var
        DKPOSAuditLogAuxInfo: Record "NPR DK POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] DK fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDKHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", DKPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DKHistoryBlocksRenameWithoutProfileAndPermission()
    var
        DKPOSAuditLogAuxInfo: Record "NPR DK POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] DK fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDKHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", DKPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ESHistoryBlocksRenameAfterProfileChange()
    var
        ESPOSAuditLogAuxInfo: Record "NPR ES POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] ES fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateESHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForFiscalizationErr, POSUnit.TableCaption(), POSUnit."No.", ESPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ESHistoryBlocksRenameWithoutProfileAndPermission()
    var
        ESPOSAuditLogAuxInfo: Record "NPR ES POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] ES fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateESHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForFiscalizationErr, POSUnit.TableCaption(), POSUnit."No.", ESPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ITHistoryBlocksRenameAfterProfileChange()
    var
        ITPOSAuditLogAuxInfo: Record "NPR IT POS Audit Log Aux Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] IT fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateITHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", ITPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ITHistoryBlocksRenameWithoutProfileAndPermission()
    var
        ITPOSAuditLogAuxInfo: Record "NPR IT POS Audit Log Aux Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] IT fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateITHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", ITPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NOHistoryBlocksRenameAfterProfileChange()
    var
        NOPOSAuditLogAuxInfo: Record "NPR NO POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] NO fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateNOHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", NOPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NOHistoryBlocksRenameWithoutProfileAndPermission()
    var
        NOPOSAuditLogAuxInfo: Record "NPR NO POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] NO fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateNOHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSignatureErr, POSUnit.TableCaption(), POSUnit."No.", NOPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RSHistoryBlocksRenameAfterProfileChange()
    var
        RSPOSAuditLogAuxInfo: Record "NPR RS POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] RS fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRSHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_DiscrepancyErr, POSUnit.TableCaption(), POSUnit."No.", RSPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RSHistoryBlocksRenameWithoutProfileAndPermission()
    var
        RSPOSAuditLogAuxInfo: Record "NPR RS POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] RS fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRSHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_DiscrepancyErr, POSUnit.TableCaption(), POSUnit."No.", RSPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SIHistoryBlocksRenameAfterProfileChange()
    var
        SIPOSAuditLogAuxInfo: Record "NPR SI POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] SI fiscal history blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateSIHistory(POSUnit);

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", SIPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SIHistoryBlocksRenameWithoutProfileAndPermission()
    var
        SIPOSAuditLogAuxInfo: Record "NPR SI POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] SI fiscal history blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateSIHistory(POSUnit);

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", SIPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ATCashRegisterBlocksRenameAfterProfileChange()
    var
        ATCashRegister: Record "NPR AT Cash Register";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] An AT cash register created at Fiskaly blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRegisteredATCashRegister(POSUnit."No.");

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_CreatedAtFiskalyErr, POSUnit.TableCaption(), POSUnit."No.", ATCashRegister.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ATCashRegisterBlocksRenameWithoutProfileAndPermission()
    var
        ATCashRegister: Record "NPR AT Cash Register";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] An AT cash register created at Fiskaly blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRegisteredATCashRegister(POSUnit."No.");

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_CreatedAtFiskalyErr, POSUnit.TableCaption(), POSUnit."No.", ATCashRegister.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ESClientBlocksRenameAfterProfileChange()
    var
        ESClient: Record "NPR ES Client";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] An ES client created at Fiskaly blocks the rename of its POS unit after the unit moves to the audit profile of another country
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRegisteredESClient(POSUnit."No.");

        VerifyRefusedAfterProfileChange(POSUnit, StrSubstNo(_CreatedAtFiskalyErr, POSUnit.TableCaption(), POSUnit."No.", ESClient.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ESClientBlocksRenameWithoutProfileAndPermission()
    var
        ESClient: Record "NPR ES Client";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] An ES client created at Fiskaly blocks the rename of its POS unit when the unit has no audit profile, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRegisteredESClient(POSUnit."No.");

        VerifyRefusedWithoutProfileAndPermission(POSUnit, StrSubstNo(_CreatedAtFiskalyErr, POSUnit.TableCaption(), POSUnit."No.", ESClient.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HistoryOfAnotherPOSUnitDoesNotBlockRename()
    var
        POSUnit: Record "NPR POS Unit";
        POSUnitWithHistory: Record "NPR POS Unit";
        AuditHandler: Code[20];
        NewNo: Code[10];
    begin
        // [SCENARIO] Existing behavior: a POS unit without fiscal history can be renamed with any country's audit handler, even when another POS unit has history in every country's table
        Initialize();

        // [GIVEN] A POS unit with fiscal history in the tables of every country
        CreatePOSUnit(POSUnitWithHistory);
        CreateATHistory(POSUnitWithHistory);
        CreateBEHistory(POSUnitWithHistory);
        CreateBGSISHistory(POSUnitWithHistory);
        CreateCROHistory(POSUnitWithHistory);
        CreateDEClient(POSUnitWithHistory."No.");
        CreateDKHistory(POSUnitWithHistory);
        CreateESHistory(POSUnitWithHistory);
        CreateITHistory(POSUnitWithHistory);
        CreateNOHistory(POSUnitWithHistory);
        CreateRSHistory(POSUnitWithHistory);
        CreateSIHistory(POSUnitWithHistory);
        CreateRegisteredATCashRegister(POSUnitWithHistory."No.");
        CreateRegisteredESClient(POSUnitWithHistory."No.");

        foreach AuditHandler in AuditHandlersWithRenameCheck() do begin
            // [GIVEN] Another POS unit with the audit handler and no fiscal history
            CreatePOSUnit(POSUnit);
            SetAuditHandler(POSUnit, AuditHandler);
            NewNo := NewPOSUnitNo();

            // [WHEN] Renaming the POS unit without history
            POSUnit.Rename(NewNo);

            // [THEN] The POS unit has the new number
            _Assert.IsTrue(POSUnit.Get(NewNo), StrSubstNo('POS unit with audit handler %1 must exist with the new number.', AuditHandler));
        end;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RecordsNotCreatedAtFiskalyDoNotBlockRename()
    var
        ATCashRegister: Record "NPR AT Cash Register";
        DEPOSUnitAuxInfo: Record "NPR DE POS Unit Aux. Info";
        ESClient: Record "NPR ES Client";
        POSUnit: Record "NPR POS Unit";
        NewNo: Code[10];
    begin
        // [SCENARIO] Existing behavior: AT cash registers, DE clients and ES clients that were never created at Fiskaly do not block the rename
        Initialize();

        // [GIVEN] A POS unit without an audit profile
        CreatePOSUnit(POSUnit);
        RemoveAuditProfile(POSUnit);

        // [GIVEN] An AT cash register without a creation time, a DE client in state Unknown and an ES client without a state
        ATCashRegister."POS Unit No." := POSUnit."No.";
        ATCashRegister.Insert(true);
        DEPOSUnitAuxInfo."POS Unit No." := POSUnit."No.";
        DEPOSUnitAuxInfo."Fiskaly Client State" := DEPOSUnitAuxInfo."Fiskaly Client State"::Unknown;
        DEPOSUnitAuxInfo.Insert(true);
        ESClient."POS Unit No." := POSUnit."No.";
        ESClient.Insert(true);
        NewNo := NewPOSUnitNo();

        // [WHEN] Renaming the POS unit
        POSUnit.Rename(NewNo);

        // [THEN] The POS unit has the new number
        _Assert.IsTrue(POSUnit.Get(NewNo), 'The POS unit must exist with the new number.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SealedPOSUnitWithBEAuditHandlerCannotBeRenamed()
    var
        BEPOSAuditLogAuxInfo: Record "NPR BE POS Audit Log Aux. Info";
        POSUnit: Record "NPR POS Unit";
        BEAuditMgt: Codeunit "NPR BE Audit Mgt.";
    begin
        // [SCENARIO] Existing behavior: a POS unit that still uses the audit handler its history belongs to cannot be renamed
        Initialize();

        // [GIVEN] A POS unit with the Belgian audit handler and a seal record
        CreatePOSUnit(POSUnit);
        CreateBEHistory(POSUnit);
        SetAuditHandler(POSUnit, CopyStr(BEAuditMgt.HandlerCode(), 1, 20));

        // [WHEN] Renaming the POS unit
        // [THEN] The rename is refused because of the seal record
        VerifyRenameRefused(POSUnit, NewPOSUnitNo(), StrSubstNo(_UsedForSealErr, POSUnit.TableCaption(), POSUnit."No.", BEPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ATHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        ATFiscalizationSetup: Record "NPR AT Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] AT fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateATHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The AT fiscalization setup exists and is turned off
        if not ATFiscalizationSetup.Get() then
            ATFiscalizationSetup.Insert();
        ATFiscalizationSetup."AT Fiscal Enabled" := false;
        ATFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForFiscalizationErr, POSStore.TableCaption(), POSStore.Code, ATPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ATHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
        ATFiscalizationSetup: Record "NPR AT Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] AT fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateATHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No AT fiscalization setup exists
        ATFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_UsedForFiscalizationErr, POSStore.TableCaption(), POSStore.Code, ATPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CROHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        CROPOSAudLogAuxInfo: Record "NPR CRO POS Aud. Log Aux. Info";
        CROFiscalizationSetup: Record "NPR CRO Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] CRO fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateCROHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The CRO fiscalization setup exists and is turned off
        if not CROFiscalizationSetup.Get() then
            CROFiscalizationSetup.Insert();
        CROFiscalizationSetup."Enable CRO Fiscal" := false;
        CROFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForSignatureErr, POSStore.TableCaption(), POSStore.Code, CROPOSAudLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CROHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        CROPOSAudLogAuxInfo: Record "NPR CRO POS Aud. Log Aux. Info";
        CROFiscalizationSetup: Record "NPR CRO Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] CRO fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateCROHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No CRO fiscalization setup exists
        CROFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_UsedForSignatureErr, POSStore.TableCaption(), POSStore.Code, CROPOSAudLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DEEstablishmentBlocksStoreRenameWhenFiscalizationIsOff()
    var
        DEEstablishment: Record "NPR DE Establishment";
        DEFiscalizationSetup: Record "NPR DE Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] A DE establishment created at Fiskaly blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDEEstablishment(POSUnit."POS Store Code", true);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The DE fiscalization setup exists and is turned off
        if not DEFiscalizationSetup.Get() then
            DEFiscalizationSetup.Insert();
        DEFiscalizationSetup."Enable DE Fiscal" := false;
        DEFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_RelatedRecordErr, POSStore.TableCaption(), POSStore.Code, DEEstablishment.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DEEstablishmentBlocksStoreRenameWithoutSetupAndPermission()
    var
        DEEstablishment: Record "NPR DE Establishment";
        DEFiscalizationSetup: Record "NPR DE Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] A DE establishment created at Fiskaly blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDEEstablishment(POSUnit."POS Store Code", true);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No DE fiscalization setup exists
        DEFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_RelatedRecordErr, POSStore.TableCaption(), POSStore.Code, DEEstablishment.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DKHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        DKPOSAuditLogAuxInfo: Record "NPR DK POS Audit Log Aux. Info";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] DK fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDKHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The DK fiscalization setup exists and is turned off
        if not DKFiscalizationSetup.Get() then
            DKFiscalizationSetup.Insert();
        DKFiscalizationSetup."Enable DK Fiscal" := false;
        DKFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForSignatureErr, POSStore.TableCaption(), POSStore.Code, DKPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DKHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        DKPOSAuditLogAuxInfo: Record "NPR DK POS Audit Log Aux. Info";
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] DK fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateDKHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No DK fiscalization setup exists
        DKFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_UsedForSignatureErr, POSStore.TableCaption(), POSStore.Code, DKPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ESHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        ESPOSAuditLogAuxInfo: Record "NPR ES POS Audit Log Aux. Info";
        ESFiscalizationSetup: Record "NPR ES Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] ES fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateESHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The ES fiscalization setup exists and is turned off
        if not ESFiscalizationSetup.Get() then
            ESFiscalizationSetup.Insert();
        ESFiscalizationSetup."ES Fiscal Enabled" := false;
        ESFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForFiscalizationErr, POSStore.TableCaption(), POSStore.Code, ESPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ESHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        ESPOSAuditLogAuxInfo: Record "NPR ES POS Audit Log Aux. Info";
        ESFiscalizationSetup: Record "NPR ES Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] ES fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateESHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No ES fiscalization setup exists
        ESFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_UsedForFiscalizationErr, POSStore.TableCaption(), POSStore.Code, ESPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NOHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        NOPOSAuditLogAuxInfo: Record "NPR NO POS Audit Log Aux. Info";
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] NO fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateNOHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The NO fiscalization setup exists and is turned off
        if not NOFiscalizationSetup.Get() then
            NOFiscalizationSetup.Insert();
        NOFiscalizationSetup."Enable NO Fiscal" := false;
        NOFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForSignatureErr, POSStore.TableCaption(), POSStore.Code, NOPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NOHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        NOPOSAuditLogAuxInfo: Record "NPR NO POS Audit Log Aux. Info";
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] NO fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateNOHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No NO fiscalization setup exists
        NOFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_UsedForSignatureErr, POSStore.TableCaption(), POSStore.Code, NOPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RSHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        RSPOSAuditLogAuxInfo: Record "NPR RS POS Audit Log Aux. Info";
        RSFiscalisationSetup: Record "NPR RS Fiscalisation Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] RS fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRSHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The RS fiscalization setup exists and is turned off
        if not RSFiscalisationSetup.Get() then
            RSFiscalisationSetup.Insert();
        RSFiscalisationSetup."Enable RS Fiscal" := false;
        RSFiscalisationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_DiscrepancyErr, POSStore.TableCaption(), POSStore.Code, RSPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RSHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        RSPOSAuditLogAuxInfo: Record "NPR RS POS Audit Log Aux. Info";
        RSFiscalisationSetup: Record "NPR RS Fiscalisation Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] RS fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateRSHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No RS fiscalization setup exists
        RSFiscalisationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_DiscrepancyErr, POSStore.TableCaption(), POSStore.Code, RSPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SIHistoryBlocksStoreRenameWhenFiscalizationIsOff()
    var
        SIPOSAuditLogAuxInfo: Record "NPR SI POS Audit Log Aux. Info";
        SIFiscalizationSetup: Record "NPR SI Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] SI fiscal history blocks the rename of its POS store when the country's fiscalization is turned off
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateSIHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] The SI fiscalization setup exists and is turned off
        if not SIFiscalizationSetup.Get() then
            SIFiscalizationSetup.Insert();
        SIFiscalizationSetup."Enable SI Fiscal" := false;
        SIFiscalizationSetup.Modify();

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForSealErr, POSStore.TableCaption(), POSStore.Code, SIPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SIHistoryBlocksStoreRenameWithoutSetupAndPermission()
    var
        SIPOSAuditLogAuxInfo: Record "NPR SI POS Audit Log Aux. Info";
        SIFiscalizationSetup: Record "NPR SI Fiscalization Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] SI fiscal history blocks the rename of its POS store when the country has no fiscalization setup, also for a user without permission to the fiscal records
        Initialize();
        CreatePOSUnit(POSUnit);
        CreateSIHistory(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [GIVEN] No SI fiscalization setup exists
        SIFiscalizationSetup.DeleteAll();

        VerifyStoreRefusedWithoutPermission(POSStore, StrSubstNo(_UsedForSealErr, POSStore.TableCaption(), POSStore.Code, SIPOSAuditLogAuxInfo.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HistoryOfAnotherPOSStoreDoesNotBlockStoreRename()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSUnitWithHistory: Record "NPR POS Unit";
        NewCode: Code[10];
    begin
        // [SCENARIO] Existing behavior: a POS store without fiscal records can be renamed, even when another POS store has records in every country's table
        Initialize();

        // [GIVEN] A POS store with fiscal records in the tables of every country
        CreatePOSUnit(POSUnitWithHistory);
        CreateATHistory(POSUnitWithHistory);
        CreateBEHistory(POSUnitWithHistory);
        CreateBGSISHistory(POSUnitWithHistory);
        CreateCROHistory(POSUnitWithHistory);
        CreateDKHistory(POSUnitWithHistory);
        CreateESHistory(POSUnitWithHistory);
        CreateITHistory(POSUnitWithHistory);
        CreateNOHistory(POSUnitWithHistory);
        CreateRSHistory(POSUnitWithHistory);
        CreateSIHistory(POSUnitWithHistory);
        CreateDEEstablishment(POSUnitWithHistory."POS Store Code", true);

        // [GIVEN] Another POS store without fiscal records
        CreatePOSUnit(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");
        NewCode := NewPOSStoreCode();

        // [WHEN] Renaming the POS store without records
        POSStore.Rename(NewCode);

        // [THEN] The POS store has the new code
        _Assert.IsTrue(POSStore.Get(NewCode), 'The POS store must exist with the new code.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DEEstablishmentNotCreatedAtFiskalyDoesNotBlockStoreRename()
    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        NewCode: Code[10];
    begin
        // [SCENARIO] Existing behavior: a DE establishment that was never created at Fiskaly does not block the rename of its POS store
        Initialize();

        // [GIVEN] A POS store with a DE establishment that is not created at Fiskaly
        CreatePOSUnit(POSUnit);
        CreateDEEstablishment(POSUnit."POS Store Code", false);
        POSStore.Get(POSUnit."POS Store Code");
        NewCode := NewPOSStoreCode();

        // [WHEN] Renaming the POS store
        POSStore.Rename(NewCode);

        // [THEN] The POS store has the new code
        _Assert.IsTrue(POSStore.Get(NewCode), 'The POS store must exist with the new code.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSStoreWithBESealsCannotBeRenamedAfterAuditProfileIsRemoved()
    var
        BEPOSAuditLogAuxInfo: Record "NPR BE POS Audit Log Aux. Info";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
    begin
        // [SCENARIO] Existing behavior: a POS store with Belgian seals cannot be renamed, whatever audit profile its POS units use
        Initialize();

        // [GIVEN] A POS store with a Belgian seal record, and a POS unit without an audit profile
        CreatePOSUnit(POSUnit);
        CreateBEHistory(POSUnit);
        RemoveAuditProfile(POSUnit);
        POSStore.Get(POSUnit."POS Store Code");

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the seal record
        VerifyStoreRenameRefused(POSStore, NewPOSStoreCode(), StrSubstNo(_UsedForSealErr, POSStore.TableCaption(), POSStore.Code, BEPOSAuditLogAuxInfo.TableCaption()));
    end;

    local procedure VerifyRefusedAfterProfileChange(var POSUnit: Record "NPR POS Unit"; ExpectedError: Text)
    var
        FRAuditMgt: Codeunit "NPR FR Audit Mgt.";
    begin
        // [GIVEN] The POS unit uses the audit profile of a country without a rename check
        SetAuditHandler(POSUnit, CopyStr(FRAuditMgt.HandlerCode(), 1, 20));

        // [WHEN] Renaming the POS unit
        // [THEN] The rename is refused because of the fiscal history
        VerifyRenameRefused(POSUnit, NewPOSUnitNo(), ExpectedError);
    end;

    local procedure VerifyRefusedWithoutProfileAndPermission(var POSUnit: Record "NPR POS Unit"; ExpectedError: Text)
    var
        LibraryLowerPermissions: Codeunit "Library - Lower Permissions";
        NewNo: Code[10];
    begin
        // [GIVEN] The POS unit has no audit profile
        RemoveAuditProfile(POSUnit);
        NewNo := NewPOSUnitNo();

        // [GIVEN] A user who can rename POS units but has no permission to the fiscal records of any country
        LibraryLowerPermissions.SetO365Basic();
        LibraryLowerPermissions.AddPermissionSet('NPR POS Unit Edit');

        // [WHEN] Renaming the POS unit
        // [THEN] The rename is refused because of the fiscal history and not because of a missing permission
        VerifyRenameRefused(POSUnit, NewNo, ExpectedError);
    end;

    local procedure VerifyRenameRefused(var POSUnit: Record "NPR POS Unit"; NewNo: Code[10]; ExpectedError: Text)
    begin
        asserterror POSUnit.Rename(NewNo);
        _Assert.ExpectedError(ExpectedError);
    end;

    local procedure VerifyStoreRefusedWithoutPermission(var POSStore: Record "NPR POS Store"; ExpectedError: Text)
    var
        LibraryLowerPermissions: Codeunit "Library - Lower Permissions";
        NewCode: Code[10];
    begin
        NewCode := NewPOSStoreCode();

        // [GIVEN] A user who can rename POS stores but has no permission to the fiscal records, except the BE, BG SIS and IT tables that every POS store rename already reads with the user's own permission
        LibraryLowerPermissions.SetO365Basic();
        LibraryLowerPermissions.AddPermissionSet('NPR POS Store Edit');

        // [WHEN] Renaming the POS store
        // [THEN] The rename is refused because of the fiscal records and not because of a missing permission
        VerifyStoreRenameRefused(POSStore, NewCode, ExpectedError);
    end;

    local procedure VerifyStoreRenameRefused(var POSStore: Record "NPR POS Store"; NewCode: Code[10]; ExpectedError: Text)
    begin
        asserterror POSStore.Rename(NewCode);
        _Assert.ExpectedError(ExpectedError);
    end;

    local procedure AuditHandlersWithRenameCheck() AuditHandlers: List of [Code[20]]
    var
        ATAuditMgt: Codeunit "NPR AT Audit Mgt.";
        BEAuditMgt: Codeunit "NPR BE Audit Mgt.";
        BGSISAuditMgt: Codeunit "NPR BG SIS Audit Mgt.";
        CROAuditMgt: Codeunit "NPR CRO Audit Mgt.";
        DEAuditMgt: Codeunit "NPR DE Audit Mgt.";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        ESAuditMgt: Codeunit "NPR ES Audit Mgt.";
        ITAuditMgt: Codeunit "NPR IT Audit Mgt.";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        RSAuditMgt: Codeunit "NPR RS Audit Mgt.";
        SIAuditMgt: Codeunit "NPR SI Audit Mgt.";
    begin
        AuditHandlers.Add(CopyStr(ATAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(BEAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(BGSISAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(CROAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(DEAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(DKAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(ESAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(ITAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(RSAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(SIAuditMgt.HandlerCode(), 1, 20));
    end;

    local procedure CreateATHistory(POSUnit: Record "NPR POS Unit")
    var
        ATPOSAuditLogAuxInfo: Record "NPR AT POS Audit Log Aux. Info";
    begin
        ATPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        ATPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        ATPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateBEHistory(POSUnit: Record "NPR POS Unit")
    var
        BEPOSAuditLogAuxInfo: Record "NPR BE POS Audit Log Aux. Info";
    begin
        BEPOSAuditLogAuxInfo."POS Entry No." := NextEntryNo();
        BEPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        BEPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        BEPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateBGSISHistory(POSUnit: Record "NPR POS Unit")
    var
        BGSISPOSAuditLogAux: Record "NPR BG SIS POS Audit Log Aux.";
    begin
        BGSISPOSAuditLogAux."POS Store Code" := POSUnit."POS Store Code";
        BGSISPOSAuditLogAux."POS Unit No." := POSUnit."No.";
        BGSISPOSAuditLogAux.Insert();
    end;

    local procedure CreateCROHistory(POSUnit: Record "NPR POS Unit")
    var
        CROPOSAudLogAuxInfo: Record "NPR CRO POS Aud. Log Aux. Info";
    begin
        CROPOSAudLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        CROPOSAudLogAuxInfo."POS Unit No." := POSUnit."No.";
        CROPOSAudLogAuxInfo.Insert();
    end;

    local procedure CreateDEClient(POSUnitNo: Code[10])
    var
        DEPOSUnitAuxInfo: Record "NPR DE POS Unit Aux. Info";
    begin
        DEPOSUnitAuxInfo."POS Unit No." := POSUnitNo;
        DEPOSUnitAuxInfo."Fiskaly Client State" := DEPOSUnitAuxInfo."Fiskaly Client State"::Registered;
        DEPOSUnitAuxInfo.Insert(true);
    end;

    local procedure CreateDKHistory(POSUnit: Record "NPR POS Unit")
    var
        DKPOSAuditLogAuxInfo: Record "NPR DK POS Audit Log Aux. Info";
    begin
        DKPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        DKPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        DKPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateESHistory(POSUnit: Record "NPR POS Unit")
    var
        ESPOSAuditLogAuxInfo: Record "NPR ES POS Audit Log Aux. Info";
    begin
        ESPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        ESPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        ESPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateITHistory(POSUnit: Record "NPR POS Unit")
    var
        ITPOSAuditLogAuxInfo: Record "NPR IT POS Audit Log Aux Info";
    begin
        ITPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        ITPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        ITPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateNOHistory(POSUnit: Record "NPR POS Unit")
    var
        NOPOSAuditLogAuxInfo: Record "NPR NO POS Audit Log Aux. Info";
    begin
        NOPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        NOPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        NOPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateRSHistory(POSUnit: Record "NPR POS Unit")
    var
        RSPOSAuditLogAuxInfo: Record "NPR RS POS Audit Log Aux. Info";
    begin
        RSPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        RSPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        RSPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateSIHistory(POSUnit: Record "NPR POS Unit")
    var
        SIPOSAuditLogAuxInfo: Record "NPR SI POS Audit Log Aux. Info";
    begin
        SIPOSAuditLogAuxInfo."POS Store Code" := POSUnit."POS Store Code";
        SIPOSAuditLogAuxInfo."POS Unit No." := POSUnit."No.";
        SIPOSAuditLogAuxInfo.Insert();
    end;

    local procedure CreateRegisteredATCashRegister(POSUnitNo: Code[10])
    var
        ATCashRegister: Record "NPR AT Cash Register";
    begin
        ATCashRegister."POS Unit No." := POSUnitNo;
        ATCashRegister."Created At" := CurrentDateTime();
        ATCashRegister.Insert(true);
    end;

    local procedure CreateRegisteredESClient(POSUnitNo: Code[10])
    var
        ESClient: Record "NPR ES Client";
    begin
        ESClient."POS Unit No." := POSUnitNo;
        ESClient.State := ESClient.State::ENABLED;
        ESClient.Insert(true);
    end;

    local procedure CreateDEEstablishment(POSStoreCode: Code[10]; CreatedAtFiskaly: Boolean)
    var
        DEEstablishment: Record "NPR DE Establishment";
    begin
        DEEstablishment."POS Store Code" := POSStoreCode;
        DEEstablishment.Created := CreatedAtFiskaly;
        DEEstablishment.Insert(true);
    end;

    local procedure NextEntryNo(): Integer
    begin
        if _LastEntryNo = 0 then
            _LastEntryNo := 1900000000;
        _LastEntryNo += 1;
        exit(_LastEntryNo);
    end;

    local procedure CreatePOSUnit(var POSUnit: Record "NPR POS Unit")
    var
        POSStore: Record "NPR POS Store";
    begin
        Clear(POSUnit);
        _LibraryPOSMasterData.CreatePOSStore(POSStore, _POSPostingProfile.Code);
        _LibraryPOSMasterData.CreatePOSUnit(POSUnit, POSStore.Code, _POSPostingProfile.Code);
    end;

    local procedure SetAuditHandler(var POSUnit: Record "NPR POS Unit"; AuditHandler: Code[20])
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        POSAuditProfile.Init();
        POSAuditProfile.Code := _LibraryUtility.GenerateRandomCode20(POSAuditProfile.FieldNo(Code), Database::"NPR POS Audit Profile");
        POSAuditProfile."Audit Handler" := AuditHandler;
        POSAuditProfile.Insert();

        POSUnit."POS Audit Profile" := POSAuditProfile.Code;
        POSUnit.Modify();
    end;

    local procedure RemoveAuditProfile(var POSUnit: Record "NPR POS Unit")
    begin
        POSUnit."POS Audit Profile" := '';
        POSUnit.Modify();
    end;

    local procedure NewPOSUnitNo(): Code[10]
    var
        POSUnit: Record "NPR POS Unit";
    begin
        exit(CopyStr(_LibraryUtility.GenerateRandomCode(POSUnit.FieldNo("No."), Database::"NPR POS Unit"), 1, MaxStrLen(POSUnit."No.")));
    end;

    local procedure NewPOSStoreCode(): Code[10]
    var
        POSStore: Record "NPR POS Store";
    begin
        exit(CopyStr(_LibraryUtility.GenerateRandomCode(POSStore.FieldNo(Code), Database::"NPR POS Store"), 1, MaxStrLen(POSStore.Code)));
    end;

    local procedure Initialize()
    var
        POSSetup: Record "NPR POS Setup";
    begin
        if _Initialized then
            exit;

        _LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        _LibraryPOSMasterData.CreateDefaultPostingSetup(_POSPostingProfile);

        _Initialized := true;
        Commit();
    end;
}
