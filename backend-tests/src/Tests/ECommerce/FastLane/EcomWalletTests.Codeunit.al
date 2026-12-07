#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 85238 "NPR Ecom Wallet Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit "Assert";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _EcomSentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        _WarningTagTok: Label '%1: warning tag %2 in ''%3''', Locked = true;
        _GivenAndWhenTok: Label '%1 | %2 | %3', Locked = true;
        _SimulatedSaveFailureTok: Label 'Simulated status save failure', Locked = true;

    #region CreateWallets — guard conditions (header exits early without processing)
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_AlreadyProcessed_NoProcessing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] CreateWallets exits without processing when wallet status is already Processed
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        EcomSalesHeader."Attr. Wallet Processing Status" := EcomSalesHeader."Attr. Wallet Processing Status"::Processed;
        EcomSalesHeader.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesLine.Get(EcomSalesLine.RecordId());
        _Assert.AreEqual(
            EcomSalesLine."Attr. Wallet Processing Status"::" ",
            EcomSalesLine."Attr. Wallet Processing Status",
            'Wallet line status should remain blank when header is already Processed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_WalletsExistFalse_NoProcessing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] CreateWallets exits without processing when there are no wallets to create ("Wallets Exist" = false on the header)
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        EcomSalesHeader."Attraction Wallets Exist" := false;
        EcomSalesHeader.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesLine.Get(EcomSalesLine.RecordId());
        _Assert.AreEqual(
            EcomSalesLine."Attr. Wallet Processing Status"::" ",
            EcomSalesLine."Attr. Wallet Processing Status",
            'Wallet line status should remain blank when "Wallets Exist" = false on the header');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_HeaderCreated_NoProcessing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] CreateWallets exits without processing when header Creation Status is Created
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesLine.Get(EcomSalesLine.RecordId());
        _Assert.AreEqual(
            EcomSalesLine."Attr. Wallet Processing Status"::" ",
            EcomSalesLine."Attr. Wallet Processing Status",
            'Wallet line status should remain blank when header Creation Status is Created');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_CaptureNotProcessed_NoProcessing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] CreateWallets exits without processing when capture is not yet done
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        EcomSalesHeader."Capture Processing Status" := EcomSalesHeader."Capture Processing Status"::Pending;
        EcomSalesHeader.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesLine.Get(EcomSalesLine.RecordId());
        _Assert.AreEqual(
            EcomSalesLine."Attr. Wallet Processing Status"::" ",
            EcomSalesLine."Attr. Wallet Processing Status",
            'Wallet line status should remain blank when capture is not yet processed');
    end;
    #endregion

    #region CreateWallets — component validation
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_ComponentVirtualItemPending_WalletSkipped()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ComponentLine: Record "NPR Ecom Sales Line";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] CreateWallets skips wallet creation when a virtual component is still pending
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'PARENT-1');
        CreateWalletComponentLine(ComponentLine, EcomSalesHeader, ParentLine."External Line ID", 'COMP-1', ParentLine."Line No." + 10000);
        // ComponentLine."Virtual Item Process Status" = blank (pending)

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        ParentLine.Get(ParentLine.RecordId());
        _Assert.AreEqual(
            ParentLine."Attr. Wallet Processing Status"::" ",
            ParentLine."Attr. Wallet Processing Status",
            'Wallet line status should remain blank when a virtual component is still pending');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_ComponentVirtualItemError_WalletLineSetToError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ComponentLine: Record "NPR Ecom Sales Line";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] CreateWallets sets wallet line and header status to Error when a virtual component has failed
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'PARENT-1');
        CreateWalletComponentLine(ComponentLine, EcomSalesHeader, ParentLine."External Line ID", 'COMP-1', ParentLine."Line No." + 10000);
        ComponentLine."Virtual Item Process Status" := ComponentLine."Virtual Item Process Status"::Error;
        ComponentLine.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        ParentLine.Get(ParentLine.RecordId());
        _Assert.AreEqual(
            ParentLine."Attr. Wallet Processing Status"::Error,
            ParentLine."Attr. Wallet Processing Status",
            'Wallet line status should be Error when a virtual component has failed');

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(
            EcomSalesHeader."Attr. Wallet Processing Status"::Error,
            EcomSalesHeader."Attr. Wallet Processing Status",
            'Header Wallet Processing Status should be Error when wallet component processing failed');
    end;
    #endregion

    #region CreateWallets — retry / failure handling (wallets disabled to simulate failure)
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_Failure_BelowMaxRetry_WalletLineNotError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] Wallet creation failure below max retry does not set Error status on wallet line
        _LibEcom.EnableAttractionWallets(false);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        // Default Max Wallet Retry Count = 3; wallet retry count starts at 0

        WalletMgt.CreateWallets(EcomSalesHeader, false, true); // UpdateRetryCount=true; count becomes 1, 1 < 3

        ParentLine.Get(ParentLine.RecordId());
        _Assert.AreNotEqual(
            ParentLine."Attr. Wallet Processing Status"::Error,
            ParentLine."Attr. Wallet Processing Status",
            'Wallet line status should not be Error when retry count is below max');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_Failure_MaxRetryReached_WalletLineError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        IncEcomSetup: Record "NPR Inc Ecom Sales Doc Setup";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] Wallet creation failure at max retry sets Error status on wallet line and header
        _LibEcom.EnableAttractionWallets(false);

        // Set max wallet retry count to 1 so a single failure with UpdateRetryCount=true triggers Error
        if not IncEcomSetup.Get() then
            IncEcomSetup.Insert();
        IncEcomSetup."Max Attr. Wallet Retry Count" := 1;
        IncEcomSetup.Modify();

        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');

        WalletMgt.CreateWallets(EcomSalesHeader, false, true); // count becomes 1, 1 >= 1 → Error

        ParentLine.Get(ParentLine.RecordId());
        _Assert.AreEqual(
            ParentLine."Attr. Wallet Processing Status"::Error,
            ParentLine."Attr. Wallet Processing Status",
            'Wallet line status should be Error when retry count reaches max');

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(
            EcomSalesHeader."Attr. Wallet Processing Status"::Error,
            EcomSalesHeader."Attr. Wallet Processing Status",
            'Header Wallet Processing Status should be Error when wallet line reaches max retries');
        _Assert.AreEqual(
            EcomSalesHeader."Virtual Items Process Status"::Error,
            EcomSalesHeader."Virtual Items Process Status",
            'Header Virtual Items Process Status should be Error when wallet line reaches max retries');
    end;
    #endregion

    #region CreateWallets — successful creation
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_Success_WalletLineProcessed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] Wallet creation succeeds: wallet line and header status become Processed and a wallet record is linked
        _LibEcom.EnableAttractionWallets(true);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        // No virtual item components → all component checks pass

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        ParentLine.Get(ParentLine.RecordId());
        _Assert.AreEqual(
            ParentLine."Attr. Wallet Processing Status"::Processed,
            ParentLine."Attr. Wallet Processing Status",
            'Wallet line status should be Processed after successful wallet creation');

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(
            EcomSalesHeader."Attr. Wallet Processing Status"::Processed,
            EcomSalesHeader."Attr. Wallet Processing Status",
            'Header Wallet Processing Status should be Processed after successful wallet creation');

        WalletAssetHeaderRef.SetRange(LinkToTableId, Database::"NPR Ecom Sales Header");
        WalletAssetHeaderRef.SetRange(LinkToSystemId, EcomSalesHeader.SystemId);
        _Assert.IsFalse(WalletAssetHeaderRef.IsEmpty(), 'A wallet reference record should be created linking the wallet to the ecom sales header');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_MultipleWalletLines_AllProcessed_HeaderProcessed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        ParentLine2: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] All wallet lines are processed → header status becomes Processed
        _LibEcom.EnableAttractionWallets(true);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        CreateWalletParentLine(ParentLine2, EcomSalesHeader, 'LINE-002');

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(
            EcomSalesHeader."Attr. Wallet Processing Status"::Processed,
            EcomSalesHeader."Attr. Wallet Processing Status",
            'Header Wallet Processing Status should be Processed when all wallet lines are successfully processed');
        _Assert.AreEqual(
            EcomSalesHeader."Virtual Items Process Status"::Processed,
            EcomSalesHeader."Virtual Items Process Status",
            'Header Virtual Items Process Status should be Processed when all wallet lines are successfully processed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_MultipleWalletLines_OneProcessed_HeaderPartiallyProcessed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        ParentLine2: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] One wallet line is processed → header status becomes Partially Processed
        _LibEcom.EnableAttractionWallets(true);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        CreateWalletParentLine(ParentLine2, EcomSalesHeader, 'LINE-002');
        ParentLine2.Subtype := ParentLine2.Subtype::Ticket;
        ParentLine2."Virtual Item Process Status" := ParentLine2."Virtual Item Process Status"::" ";
        ParentLine2.Modify();  // Make this line fail wallet creation so only one line is processed

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(
            EcomSalesHeader."Attr. Wallet Processing Status"::"Partially Processed",
            EcomSalesHeader."Attr. Wallet Processing Status",
            'Header Wallet Processing Status should be Partially Processed when only some wallet lines are successfully processed');
        _Assert.AreEqual(
            EcomSalesHeader."Virtual Items Process Status"::"Partially Processed",
            EcomSalesHeader."Virtual Items Process Status",
            'Header Virtual Items Process Status should be Partially Processed when only some wallet lines are successfully processed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_MultipleWalletLines_OneComponentError_HeaderError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ComponentLine: Record "NPR Ecom Sales Line";
        ParentLine: Record "NPR Ecom Sales Line";
        ParentLine2: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        // [Scenario] One wallet line has a failed component → that wallet line becomes Error → header becomes Error
        _LibEcom.EnableAttractionWallets(true);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        CreateWalletParentLine(ParentLine2, EcomSalesHeader, 'LINE-002');
        CreateWalletComponentLine(ComponentLine, EcomSalesHeader, ParentLine2."External Line ID", 'COMP-1', ParentLine2."Line No." + 10000);
        ComponentLine."Virtual Item Process Status" := ComponentLine."Virtual Item Process Status"::Error;
        ComponentLine.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(
            EcomSalesHeader."Attr. Wallet Processing Status"::Error,
            EcomSalesHeader."Attr. Wallet Processing Status",
            'Header status should be Error when at least one wallet line has a failed component');
    end;
    #endregion

    #region CreateWallets - sell-to email reference
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_SellToEmail_StoredAsLooseReference()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        WalletHeaderEntryNos: List of [Integer];
        Email: Text[80];
    begin
        // [Scenario] The buyer email is written to the wallet as a loose, searchable reference - table id 0 with a null
        // system id - and not as a record link. That is the only shape UpdateEmailAddressOnAllWallets() looks for, and it
        // keeps the email row from colliding with the header record link written for the same wallet.
        _LibEcom.EnableAttractionWallets(true);
        Email := UniqueEmail();
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        EcomSalesHeader."Sell-to Email" := Email;
        EcomSalesHeader.Modify();
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'One wallet should have been created for the single wallet line');
        _Assert.AreEqual(
            1,
            CountEmailReferences(WalletHeaderEntryNos.Get(1), Email),
            'The wallet should carry exactly one email reference, stored with table id 0 and a null system id');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_NoSellToEmail_NoLooseReference()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        WalletHeaderEntryNos: List of [Integer];
    begin
        // [Scenario] A blank sell-to email writes no reference at all. An empty reference row would be matched wholesale by
        // UpdateEmailAddressOnAllWallets('', ...) across unrelated wallets, so the blank must not reach the wallet.
        _LibEcom.EnableAttractionWallets(true);
        SetupHeaderForWalletProcessing(EcomSalesHeader);  // the library helper leaves "Sell-to Email" blank
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'One wallet should have been created for the single wallet line');
        _Assert.AreEqual(
            0,
            CountLooseReferences(WalletHeaderEntryNos.Get(1)),
            'No loose reference row should be written for a wallet whose document has no sell-to email');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_QuantityTwo_EmailReferenceOnEveryWallet()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        WalletHeaderEntryNos: List of [Integer];
        Email: Text[80];
        WalletHeaderEntryNo: Integer;
    begin
        // [Scenario] A wallet line of quantity 2 creates one wallet per unit, and each of them gets its own email reference -
        // the reference is written inside the per-wallet loop, not once per line.
        _LibEcom.EnableAttractionWallets(true);
        Email := UniqueEmail();
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        EcomSalesHeader."Sell-to Email" := Email;
        EcomSalesHeader.Modify();
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        ParentLine.Quantity := 2;
        ParentLine.Modify();

        WalletMgt.CreateWallets(EcomSalesHeader, false, false);

        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(2, WalletHeaderEntryNos.Count(), 'Two wallets should have been created for a wallet line of quantity 2');
        foreach WalletHeaderEntryNo in WalletHeaderEntryNos do
            _Assert.AreEqual(
                1,
                CountEmailReferences(WalletHeaderEntryNo, Email),
                'Every wallet created for the line should carry exactly one email reference');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateWallets_SellToEmail_EmailChangeRewritesReference()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ParentLine: Record "NPR Ecom Sales Line";
        AttractionWalletFacade: Codeunit "NPR AttractionWalletFacade";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        WalletHeaderEntryNos: List of [Integer];
        Email: Text[80];
        NewEmail: Text[80];
    begin
        // [Scenario] End to end through the production consumer: the reference the ecom track writes must be reachable by
        // UpdateEmailAddressOnAllWallets(). That procedure matches on an exact reference filter within table id 0 and a null
        // system id, so a row written in any other shape leaves the wallet holding the old address forever.
        _LibEcom.EnableAttractionWallets(true);
        Email := UniqueEmail();
        NewEmail := UniqueEmail();
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        EcomSalesHeader."Sell-to Email" := Email;
        EcomSalesHeader.Modify();
        CreateWalletParentLine(ParentLine, EcomSalesHeader, 'LINE-001');
        WalletMgt.CreateWallets(EcomSalesHeader, false, false);
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'One wallet should have been created for the single wallet line');

        AttractionWalletFacade.UpdateEmailAddressOnAllWallets(Email, NewEmail);

        _Assert.AreEqual(
            0,
            CountEmailReferences(WalletHeaderEntryNos.Get(1), Email),
            'The old address should be gone from the wallet after the email change');
        _Assert.AreEqual(
            1,
            CountEmailReferences(WalletHeaderEntryNos.Get(1), NewEmail),
            'The wallet email reference should have been rewritten to the new address');
    end;
    #endregion

    #region Processor retry
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenOneLineProcessedAndOneLineWithoutWalletLink_WhenSecondLineIsProcessedWithJobFlags_ThenOnlyTheSecondLineGetsWallets()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstLine: Record "NPR Ecom Sales Line";
        SecondLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
    begin
        // [SCENARIO] A wallet line with no wallet link gets one wallet per unit when another wallet line of the same document already has its wallet, and the other line keeps its one wallet link.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S1.a: a document with wallet line A of quantity 1 that an earlier processor run completed with 1 wallet and 1 wallet link, and wallet line B of quantity 2 with no wallet link
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(FirstLine, EcomSalesHeader, 'LINE-A');
        CreateWalletParentLine(SecondLine, EcomSalesHeader, 'LINE-B');
        SecondLine.Quantity := 2;
        SecondLine.Modify();
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(FirstLine, false, true);

        // [WHEN] the processor runs for line B with job flags
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(SecondLine, false, true);
        SentryCapture.Stop();

        // [THEN] line A keeps 1 wallet link and stays Processed, line B has 2 wallets and 2 wallet links and is Processed, the document has 3 wallets and wallet status Processed
        FirstLine.Get(FirstLine.RecordId());
        SecondLine.Get(SecondLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, CountWalletLinks(FirstLine), 'S1.a: wallet links of line A');
        _Assert.AreEqual(FirstLine."Attr. Wallet Processing Status"::Processed, FirstLine."Attr. Wallet Processing Status", 'S1.a: status of line A');
        _Assert.AreEqual(2, CountWalletLinks(SecondLine), 'S1.a: wallet links of line B');
        _Assert.AreEqual(2, CountWalletsOfLine(SecondLine), 'S1.a: wallets of line B');
        _Assert.AreEqual(3, WalletHeaderEntryNos.Count(), 'S1.a: wallets of the document');
        _Assert.AreEqual(SecondLine."Attr. Wallet Processing Status"::Processed, SecondLine."Attr. Wallet Processing Status", 'S1.a: status of line B');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Processed, EcomSalesHeader."Attr. Wallet Processing Status", 'S1.a: document wallet status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenWalletWithTicketAndThreeRecordedFailedSaves_WhenLineIsReprocessedWithJobFlags_ThenNoWalletIsAddedAndAttemptCounted()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        TicketLine: Record "NPR Ecom Sales Line";
        Ticket: Record "NPR TM Ticket";
        AttractionWallet: Record "NPR AttractionWallet";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        WalletsHoldingTicket: List of [Integer];
        WalletBeforeRetry: Integer;
        WalletLinkBeforeRetry: Integer;
        WalletCountBefore: Integer;
        RetryCountAfterFailedRuns: Integer;
        ErrorTextAfterFailedRuns: Text;
    begin
        // [SCENARIO] A wallet line whose wallet and ticket were created by three job runs whose failed status saves were each recorded as a failed attempt completes on the next job run with that one wallet, the ticket in it, the attempt counted and no count warning.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S2.a: a maximum retry count of 5, and a wallet line of quantity 1 with one Processed ticket component whose reservation has an issued ticket, on which the processor ran 3 times with job flags and each status save failed
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'PARENT-1');
        CreateTicketComponentLine(TicketLine, Ticket, EcomSalesHeader, EcomSalesLine."External Line ID");
        SentryCapture.Start();
        RunProcessorWithFailedStatusSaves('S2.a', EcomSalesLine, 3);
        // [GIVEN] the failed runs left 1 wallet holding the ticket, 1 wallet link and an empty line status, and the retry count and error text they left are recorded
        RetryCountAfterFailedRuns := EcomSalesLine."Attr. Wallet Retry Count";
        ErrorTextAfterFailedRuns := EcomSalesLine."Attr. Wallet Process ErrMsg";
        WalletBeforeRetry := GetFirstWalletOfLine(EcomSalesLine);
        WalletLinkBeforeRetry := GetFirstWalletLinkHeaderEntryNo(EcomSalesLine);
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.a: wallet links of the line after the failed runs');
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S2.a: wallets of the document after the failed runs');
        FindWalletsHoldingTicket(Ticket, WalletsHoldingTicket);
        _Assert.AreEqual(1, WalletsHoldingTicket.Count(), 'S2.a: wallets that hold the ticket after the failed runs');
        _Assert.AreEqual(WalletBeforeRetry, WalletsHoldingTicket.Get(1), 'S2.a: wallet that holds the ticket after the failed runs, the wallet of the line');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesLine."Attr. Wallet Processing Status", 'S2.a: line status after the failed runs');
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] the processor runs for the line again with job flags
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the line has 1 wallet link and the document 1 wallet, both the ones that existed before the retry, the ticket is in that wallet, the line is Processed with no error text and retry count 4 after the failed runs left retry count 3 and the save error, the document wallet status and virtual item status are Processed, no count warning is sent, and the failed saves of the document sent one status save warning
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S2.a: wallets in the database');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.a: wallet links of the line');
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S2.a: wallets of the document');
        _Assert.AreEqual(WalletLinkBeforeRetry, GetFirstWalletLinkHeaderEntryNo(EcomSalesLine), 'S2.a: wallet link of the line, the one from before the retry');
        _Assert.AreEqual(WalletBeforeRetry, GetFirstWalletOfLine(EcomSalesLine), 'S2.a: wallet of the line, the one from before the retry');
        FindWalletsHoldingTicket(Ticket, WalletsHoldingTicket);
        _Assert.AreEqual(1, WalletsHoldingTicket.Count(), 'S2.a: wallets that hold the ticket');
        _Assert.AreEqual(WalletBeforeRetry, WalletsHoldingTicket.Get(1), 'S2.a: wallet that holds the ticket, the one from before the retry');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S2.a: line status');
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", 'S2.a: line error text');
        _Assert.AreEqual(
            StrSubstNo(_GivenAndWhenTok, 4, 3, _SimulatedSaveFailureTok),
            StrSubstNo(_GivenAndWhenTok, EcomSalesLine."Attr. Wallet Retry Count", RetryCountAfterFailedRuns, ErrorTextAfterFailedRuns),
            'S2.a: retry count after the run | retry count after the failed runs | error text after the failed runs');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Processed, EcomSalesHeader."Attr. Wallet Processing Status", 'S2.a: document wallet status');
        _Assert.AreEqual(EcomSalesHeader."Virtual Items Process Status"::Processed, EcomSalesHeader."Virtual Items Process Status", 'S2.a: document virtual item status');
        _Assert.AreEqual(0, _EcomSentrySubs.Attempts('link_count_mismatch'), 'S2.a: count warnings');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_save_failed'), 'S2.a: status save warnings for the document');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTicketMovedToAnotherWalletAfterFailedStatusSave_WhenLineIsProcessedAgainWithJobFlags_ThenTicketStaysInThatWallet()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        TicketLine: Record "NPR Ecom Sales Line";
        Ticket: Record "NPR TM Ticket";
        AttractionWallet: Record "NPR AttractionWallet";
        AttractionWalletFacade: Codeunit "NPR AttractionWalletFacade";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletsHoldingTicket: List of [Integer];
        SecondWalletReferenceNo: Text[50];
        SecondWalletEntryNo: Integer;
        WalletCountBefore: Integer;
        RetryCountAfterFailedRun: Integer;
        ErrorTextAfterFailedRun: Text;
    begin
        // [SCENARIO] A ticket that was moved to a wallet with no link to the line, after a processor run whose status save failed and was recorded as a failed attempt, stays in that wallet when the job processes the line again.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S2.b: a maximum retry count of 5, and a wallet line of quantity 1 with one Processed ticket component whose reservation has an issued ticket, on which the processor ran once with job flags and the status save failed, after which the ticket was moved to a second wallet with no wallet link to the line
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'PARENT-1');
        CreateTicketComponentLine(TicketLine, Ticket, EcomSalesHeader, EcomSalesLine."External Line ID");
        SentryCapture.Start();
        RunProcessorWithFailedStatusSaves('S2.b', EcomSalesLine, 1);
        RetryCountAfterFailedRun := EcomSalesLine."Attr. Wallet Retry Count";
        ErrorTextAfterFailedRun := EcomSalesLine."Attr. Wallet Process ErrMsg";
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.b: wallet links of the line after the failed run');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesLine."Attr. Wallet Processing Status", 'S2.b: line status after the failed run');
        FindWalletsHoldingTicket(Ticket, WalletsHoldingTicket);
        _Assert.AreEqual(1, WalletsHoldingTicket.Count(), 'S2.b: wallets that hold the ticket after the failed run');
        _Assert.AreEqual(GetFirstWalletOfLine(EcomSalesLine), WalletsHoldingTicket.Get(1), 'S2.b: wallet that holds the ticket after the failed run, the wallet of the line');
        SecondWalletEntryNo := AttractionWalletFacade.CreateWallet('', 'Second wallet', SecondWalletReferenceNo);
        AddTicketToWallet(SecondWalletEntryNo, Ticket);
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] the processor runs for the line again with job flags
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the line has 1 wallet link, the ticket is only in the second wallet, and the line is Processed after the failed run left retry count 1 and the save error
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S2.b: wallets in the database');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.b: wallet links of the line');
        FindWalletsHoldingTicket(Ticket, WalletsHoldingTicket);
        _Assert.AreEqual(1, WalletsHoldingTicket.Count(), 'S2.b: wallets that hold the ticket');
        _Assert.AreEqual(SecondWalletEntryNo, WalletsHoldingTicket.Get(1), 'S2.b: wallet that holds the ticket');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S2.b: line status');
        _Assert.AreEqual(
            StrSubstNo(_GivenAndWhenTok, EcomSalesLine."Attr. Wallet Processing Status"::Processed, 1, _SimulatedSaveFailureTok),
            StrSubstNo(_GivenAndWhenTok, EcomSalesLine."Attr. Wallet Processing Status", RetryCountAfterFailedRun, ErrorTextAfterFailedRun),
            'S2.b: line status after the run | retry count after the failed run | error text after the failed run');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenWalletLinksEqualToQuantityStoredBeforeRun_WhenLineIsProcessedWithJobFlags_ThenNoWalletIsCreated()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        AttractionWallet: Record "NPR AttractionWallet";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        WalletCountBefore: Integer;
    begin
        // [SCENARIO] A wallet line whose 2 wallet links were stored before this session ran the processor gets no new wallet and becomes Processed.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S2.c: a wallet line of quantity 2 with no component and an empty status, with 2 wallets and 2 wallet links that the test stores before the processor runs
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        EcomSalesLine.Quantity := 2;
        EcomSalesLine.Modify();
        CreateLinkedWallets(EcomSalesHeader, EcomSalesLine, 2);
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] the processor runs for the line with job flags
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the line keeps 2 wallet links, the document keeps 2 wallets, and the line is Processed
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S2.c: wallets in the database');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(2, CountWalletLinks(EcomSalesLine), 'S2.c: wallet links of the line');
        _Assert.AreEqual(2, WalletHeaderEntryNos.Count(), 'S2.c: wallets of the document');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S2.c: line status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineInErrorWithWallet_WhenUserProcessesLine_ThenLineCompletes()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        AttractionWallet: Record "NPR AttractionWallet";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        WalletCountBefore: Integer;
        EarlierErrorTok: Label 'Earlier wallet creation failure', Locked = true;
    begin
        // [SCENARIO] A wallet line in Error that already has its wallet completes with no new wallet when a user processes it, and its retry count stays.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S2.d: a wallet line of quantity 1 with no component, 1 wallet and 1 wallet link, status Error with an error text and retry count 3, on a document with wallet status Error
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        CreateLinkedWallets(EcomSalesHeader, EcomSalesLine, 1);
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesLine."Attr. Wallet Processing Status" := EcomSalesLine."Attr. Wallet Processing Status"::Error;
        EcomSalesLine."Attr. Wallet Process ErrMsg" := EarlierErrorTok;
        EcomSalesLine."Attr. Wallet Retry Count" := 3;
        EcomSalesLine.Modify();
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Attr. Wallet Processing Status" := EcomSalesHeader."Attr. Wallet Processing Status"::Error;
        EcomSalesHeader.Modify();
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] a user runs "Process Virtual Item" for the line
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, true, false);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the document keeps 1 wallet and the line 1 wallet link, the line is Processed with no error text and retry count 3, and the document wallet status is Processed
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S2.d: wallets in the database');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S2.d: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.d: wallet links of the line');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S2.d: line status');
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", 'S2.d: line error text');
        _Assert.AreEqual(3, EcomSalesLine."Attr. Wallet Retry Count", 'S2.d: retry count');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Processed, EcomSalesHeader."Attr. Wallet Processing Status", 'S2.d: document wallet status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenWalletsDisabledAfterFailedStatusSave_WhenLineIsProcessedAgainWithJobFlags_ThenLineCompletes()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        AttractionWallet: Record "NPR AttractionWallet";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        WalletCountBefore: Integer;
        RetryCountAfterFailedRun: Integer;
        ErrorTextAfterFailedRun: Text;
    begin
        // [SCENARIO] A wallet line whose wallet was created by a processor run with a failed status save, recorded as a failed attempt, completes on the next job run, also when attraction wallets were disabled in between.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S2.e: a maximum retry count of 5, and a wallet line of quantity 1 with no component, on which the processor ran once with job flags and the status save failed, leaving 1 wallet, 1 wallet link and an empty status, after which attraction wallets were disabled
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        SentryCapture.Start();
        RunProcessorWithFailedStatusSaves('S2.e', EcomSalesLine, 1);
        RetryCountAfterFailedRun := EcomSalesLine."Attr. Wallet Retry Count";
        ErrorTextAfterFailedRun := EcomSalesLine."Attr. Wallet Process ErrMsg";
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S2.e: wallets of the document after the failed run');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.e: wallet links of the line after the failed run');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesLine."Attr. Wallet Processing Status", 'S2.e: line status after the failed run');
        _LibEcom.EnableAttractionWallets(false);
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] the processor runs for the line again with job flags
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the line keeps 1 wallet link and the document 1 wallet, and the line is Processed with no error text after the failed run left retry count 1 and the save error
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S2.e: wallets in the database');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S2.e: wallet links of the line');
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S2.e: wallets of the document');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S2.e: line status');
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", 'S2.e: line error text');
        _Assert.AreEqual(
            StrSubstNo(_GivenAndWhenTok, EcomSalesLine."Attr. Wallet Processing Status"::Processed, 1, _SimulatedSaveFailureTok),
            StrSubstNo(_GivenAndWhenTok, EcomSalesLine."Attr. Wallet Processing Status", RetryCountAfterFailedRun, ErrorTextAfterFailedRun),
            'S2.e: line status after the run | retry count after the failed run | error text after the failed run');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineSavedProcessed_WhenFailedCreationIsHandled_ThenLineAndDocumentStayProcessed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        WalletHeaderEntryNos: List of [Integer];
        VirtualItemsStatusBefore: Enum "NPR EcomVirtualItemDocStatus";
        SimulatedCreationFailureTok: Label 'Simulated creation failure', Locked = true;
    begin
        // [SCENARIO] A failed creation result handled for a wallet line that another session already saved Processed leaves the line and the document as they are.
        // [GIVEN] a maximum wallet retry count of 1
        _LibEcom.GetIncEcomSalesDocSetup(IncEcomSalesDocSetup);
        IncEcomSalesDocSetup."Max Attr. Wallet Retry Count" := 1;
        IncEcomSalesDocSetup.Modify();
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S3.a: a wallet line of quantity 1 with 1 wallet and 1 wallet link, saved Processed by another session with no error text and retry count 1, on a document with wallet status Processed
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        CreateLinkedWallets(EcomSalesHeader, EcomSalesLine, 1);
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesLine."Attr. Wallet Processing Status" := EcomSalesLine."Attr. Wallet Processing Status"::Processed;
        EcomSalesLine."Attr. Wallet Process ErrMsg" := '';
        EcomSalesLine."Attr. Wallet Retry Count" := 1;
        EcomSalesLine.Modify();
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Attr. Wallet Processing Status" := EcomSalesHeader."Attr. Wallet Processing Status"::Processed;
        EcomSalesHeader.Modify();
        VirtualItemsStatusBefore := EcomSalesHeader."Virtual Items Process Status";

        // [WHEN] the status save runs alone for a failed creation result with the attempt counted
        WalletMgt.HandleResponse(false, EcomSalesHeader, EcomSalesLine, true, SimulatedCreationFailureTok);

        // [THEN] the line keeps 1 wallet and 1 wallet link, stays Processed with no error text and retry count 1, and the document wallet status stays Processed and its virtual item status unchanged
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S3.a: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S3.a: wallet links of the line');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S3.a: line status');
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", 'S3.a: line error text');
        _Assert.AreEqual(1, EcomSalesLine."Attr. Wallet Retry Count", 'S3.a: retry count');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Processed, EcomSalesHeader."Attr. Wallet Processing Status", 'S3.a: document wallet status');
        _Assert.AreEqual(VirtualItemsStatusBefore, EcomSalesHeader."Virtual Items Process Status", 'S3.a: document virtual item status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineProcessedByAnotherSession_WhenStaleLineIsProcessedWithJobFlags_ThenNothingChanges()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        StaleEcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        VirtualItemsStatusBefore: Enum "NPR EcomVirtualItemDocStatus";
    begin
        // [SCENARIO] A job run for a wallet line that another session saved Processed after the caller read it creates no wallet and counts no attempt.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S3.d: a wallet line of quantity 1 with no component line, 1 wallet and 1 wallet link, that the caller read with an empty status and another session then saved Processed with no error text and retry count 1, on a document with wallet status Processed
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        CreateLinkedWallets(EcomSalesHeader, EcomSalesLine, 1);
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        StaleEcomSalesLine := EcomSalesLine;
        EcomSalesLine."Attr. Wallet Processing Status" := EcomSalesLine."Attr. Wallet Processing Status"::Processed;
        EcomSalesLine."Attr. Wallet Process ErrMsg" := '';
        EcomSalesLine."Attr. Wallet Retry Count" := 1;
        EcomSalesLine.Modify();
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Attr. Wallet Processing Status" := EcomSalesHeader."Attr. Wallet Processing Status"::Processed;
        EcomSalesHeader.Modify();
        VirtualItemsStatusBefore := EcomSalesHeader."Virtual Items Process Status";

        // [WHEN] the processor runs with job flags for the copy of the line that still has the empty status
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(StaleEcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] the line keeps 1 wallet and 1 wallet link, stays Processed with no error text and retry count 1, and the document wallet status stays Processed and its virtual item status unchanged
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S3.d: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S3.d: wallet links of the line');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", 'S3.d: line status');
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", 'S3.d: line error text');
        _Assert.AreEqual(1, EcomSalesLine."Attr. Wallet Retry Count", 'S3.d: retry count');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Processed, EcomSalesHeader."Attr. Wallet Processing Status", 'S3.d: document wallet status');
        _Assert.AreEqual(VirtualItemsStatusBefore, EcomSalesHeader."Virtual Items Process Status", 'S3.d: document virtual item status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTwoLinesWithMoreWalletLinksThanQuantity_WhenEachLineIsProcessedWithJobFlags_ThenNoNewWalletAndOneCountWarning()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstLine: Record "NPR Ecom Sales Line";
        SecondLine: Record "NPR Ecom Sales Line";
        AttractionWallet: Record "NPR AttractionWallet";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        WalletCountBefore: Integer;
        CountWarningText: Text;
    begin
        // [SCENARIO] Two wallet lines of quantity 1 on one document, each with 2 wallet links, get no new wallet and become Processed, and one count warning for the document gives found 2 and expected 1.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S4.a: a document with two wallet lines of quantity 1 and an empty status, each with 2 wallets and 2 wallet links that the test stores before the processor runs
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(FirstLine, EcomSalesHeader, 'LINE-001');
        CreateWalletParentLine(SecondLine, EcomSalesHeader, 'LINE-002');
        CreateLinkedWallets(EcomSalesHeader, FirstLine, 2);
        CreateLinkedWallets(EcomSalesHeader, SecondLine, 2);
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] the processor runs once for each line with job flags
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(FirstLine, false, true);
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(SecondLine, false, true);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the document keeps 4 wallets, each line keeps 2 wallet links to 2 wallets and is Processed with no error text and retry count 1, and the document is Processed
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S4.a: wallets in the database');
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(4, WalletHeaderEntryNos.Count(), 'S4.a: wallets of the document');
        AssertStoredWalletLinksRow('S4.a', EcomSalesHeader, FirstLine, 2);
        AssertStoredWalletLinksRow('S4.a', EcomSalesHeader, SecondLine, 2);
        // [THEN] one count warning for the document names the document and the first line and gives found 2 and expected 1
        CountWarningText := _EcomSentrySubs.GetWarningText('link_count_mismatch');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('link_count_mismatch'), 'S4.a: count warnings for the document');
        _Assert.AreEqual(EcomSalesHeader."Entry No.", WarningTagAsBigInteger(CountWarningText, 'e-com.entry_no'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.entry_no', CountWarningText));
        _Assert.AreEqual(FirstLine."Line No.", WarningTagAsInteger(CountWarningText, 'e-com.line_no'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.line_no', CountWarningText));
        _Assert.AreEqual(2, WarningTagAsInteger(CountWarningText, 'e-com.link_count'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.link_count', CountWarningText));
        _Assert.AreEqual(1, WarningTagAsInteger(CountWarningText, 'e-com.expected_count'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.expected_count', CountWarningText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenFewerWalletLinksThanQuantity_WhenLineIsProcessedWithJobFlags_ThenNoWalletIsCreatedAndCountMessageReachesSentry()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        AttractionWallet: Record "NPR AttractionWallet";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        WalletCountBefore: Integer;
        CountWarningText: Text;
    begin
        // [SCENARIO] A wallet line of quantity 2 with 1 wallet link gets no new wallet, becomes Processed, and sends one count warning with found 1 and expected 2.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S4.b: a wallet line of quantity 2 with an empty status and 1 wallet with 1 wallet link that the test stores before the processor runs
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        EcomSalesLine.Quantity := 2;
        EcomSalesLine.Modify();
        CreateLinkedWallets(EcomSalesHeader, EcomSalesLine, 1);
        WalletCountBefore := AttractionWallet.Count();

        // [WHEN] the processor runs for the line with job flags
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] the database has no new wallet, the document keeps 1 wallet, the line keeps 1 wallet link to 1 wallet and is Processed with no error text and retry count 1, and the document is Processed
        _Assert.AreEqual(WalletCountBefore, AttractionWallet.Count(), 'S4.b: wallets in the database');
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S4.b: wallets of the document');
        AssertStoredWalletLinksRow('S4.b', EcomSalesHeader, EcomSalesLine, 1);
        // [THEN] one count warning for the document names the document and the line and gives found 1 and expected 2
        CountWarningText := _EcomSentrySubs.GetWarningText('link_count_mismatch');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('link_count_mismatch'), 'S4.b: count warnings for the document');
        _Assert.AreEqual(EcomSalesHeader."Entry No.", WarningTagAsBigInteger(CountWarningText, 'e-com.entry_no'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.entry_no', CountWarningText));
        _Assert.AreEqual(EcomSalesLine."Line No.", WarningTagAsInteger(CountWarningText, 'e-com.line_no'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.line_no', CountWarningText));
        _Assert.AreEqual(1, WarningTagAsInteger(CountWarningText, 'e-com.link_count'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.link_count', CountWarningText));
        _Assert.AreEqual(2, WarningTagAsInteger(CountWarningText, 'e-com.expected_count'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.expected_count', CountWarningText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFails_WhenLineIsProcessedWithJobFlags_ThenTheAttemptIsRecordedAndOneWarningIsSent()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
        WalletHeaderEntryNos: List of [Integer];
        RunSucceeded: Boolean;
        SaveFailedText: Text;
    begin
        // [SCENARIO] When the status save fails after a successful creation step on the job path, the wallet stays, the processor returns with no error, the line records the attempt with the save error, and one status save warning is sent for the document.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S5.a: a maximum retry count of 5, a wallet line of quantity 1 with no wallet link and no component, and a status save that fails when it marks the line Processed
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        BindSubscription(WalletSaveFailure);
        WalletSaveFailure.SetTargetLine(EcomSalesLine);

        // [WHEN] the wallet job runs the processor for the line
        SentryCapture.Start();
        RunSucceeded := RunProcessorAsJob(EcomSalesLine);
        UnbindSubscription(WalletSaveFailure);
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the document has 1 wallet and the line 1 wallet link to an existing wallet, and the line has an empty status, retry count 1 and the save error as error text
        _Assert.AreEqual(true, RunSucceeded, 'S5.a: processor run without error');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S5.a: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S5.a: wallet links of the line');
        _Assert.AreEqual(1, CountWalletsOfLine(EcomSalesLine), 'S5.a: existing wallets that the line links to');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesLine."Attr. Wallet Processing Status", 'S5.a: line status');
        _Assert.AreEqual(1, EcomSalesLine."Attr. Wallet Retry Count", 'S5.a: retry count');
        _Assert.AreEqual(_SimulatedSaveFailureTok, EcomSalesLine."Attr. Wallet Process ErrMsg", 'S5.a: line error text');
        // [THEN] one status save warning is sent for the document, with the save error, its error code and a recorded attempt
        SaveFailedText := _EcomSentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_save_failed'), 'S5.a: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.a', SaveFailedText, 'true');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFails_WhenUserProcessesLine_ThenUserSeesTheSaveErrorAndTheErrorTextIsStored()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
        WalletHeaderEntryNos: List of [Integer];
        SaveFailedText: Text;
    begin
        // [SCENARIO] When the status save fails after a successful creation step on the page action, the user sees the save error, the wallet stays, and the line stores the save error with no retry count.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S5.b: a maximum retry count of 5, a wallet line of quantity 1 with no wallet link and no component, and a status save that fails when it marks the line Processed
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        BindSubscription(WalletSaveFailure);
        WalletSaveFailure.SetTargetLine(EcomSalesLine);

        // [WHEN] a user runs "Process Virtual Item" for the line
        SentryCapture.Start();
        asserterror WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, true, false);

        // [THEN] the user sees the save error
        _Assert.ExpectedError(_SimulatedSaveFailureTok);
        UnbindSubscription(WalletSaveFailure);
        SentryCapture.Stop();

        // [THEN] the document keeps 1 wallet and the line 1 wallet link to an existing wallet, and the line has an empty status, retry count 0 and the save error as error text
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S5.b: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S5.b: wallet links of the line');
        _Assert.AreEqual(1, CountWalletsOfLine(EcomSalesLine), 'S5.b: existing wallets that the line links to');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesLine."Attr. Wallet Processing Status", 'S5.b: line status');
        _Assert.AreEqual(0, EcomSalesLine."Attr. Wallet Retry Count", 'S5.b: retry count');
        _Assert.AreEqual(_SimulatedSaveFailureTok, EcomSalesLine."Attr. Wallet Process ErrMsg", 'S5.b: line error text');
        // [THEN] one status save warning is sent for the document, with the save error, its error code and a recorded attempt, and no "gave up" warning is sent
        SaveFailedText := _EcomSentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_save_failed'), 'S5.b: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.b', SaveFailedText, 'true');
        _Assert.AreEqual(0, _EcomSentrySubs.Attempts('retries_exhausted'), 'S5.b: gave up warnings');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFailsEveryTime_WhenJobReachesTheRetryLimit_ThenLineAndDocumentGoToErrorAndGaveUpIsSentOnce()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
        WalletHeaderEntryNos: List of [Integer];
        FirstRunSucceeded: Boolean;
        SecondRunSucceeded: Boolean;
        GaveUpText: Text;
        SaveFailedText: Text;
    begin
        // [SCENARIO] When the status save fails on every job run, the run that reaches the maximum retry count sets the line and the document to Error, and one "gave up" warning gives the attempts of the line and the retry limit of the setup.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S5.c: a maximum retry count of 2, a wallet line of quantity 1 with no wallet link and no component, and a status save that fails when it marks the line Processed
        SetMaxWalletRetryCount(2);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        BindSubscription(WalletSaveFailure);
        WalletSaveFailure.SetTargetLine(EcomSalesLine);

        // [WHEN] the wallet job runs the processor two times for the line
        SentryCapture.Start();
        FirstRunSucceeded := RunProcessorAsJob(EcomSalesLine);
        SecondRunSucceeded := RunProcessorAsJob(EcomSalesLine);
        UnbindSubscription(WalletSaveFailure);
        SentryCapture.Stop();

        // [THEN] both runs end with no error, the line is Error with retry count 2 and the save error as error text, the document wallet status is Error, and the document has 1 wallet and the line 1 wallet link
        _Assert.AreEqual(true, FirstRunSucceeded, 'S5.c: first run without error');
        _Assert.AreEqual(true, SecondRunSucceeded, 'S5.c: second run without error');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Error, EcomSalesLine."Attr. Wallet Processing Status", 'S5.c: line status');
        _Assert.AreEqual(2, EcomSalesLine."Attr. Wallet Retry Count", 'S5.c: retry count');
        _Assert.AreEqual(_SimulatedSaveFailureTok, EcomSalesLine."Attr. Wallet Process ErrMsg", 'S5.c: line error text');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Error, EcomSalesHeader."Attr. Wallet Processing Status", 'S5.c: document wallet status');
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S5.c: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S5.c: wallet links of the line');
        _Assert.AreEqual(1, CountWalletsOfLine(EcomSalesLine), 'S5.c: existing wallets that the line links to');
        // [THEN] one "gave up" warning gives 2 attempts and the retry limit 2
        GaveUpText := _EcomSentrySubs.GetWarningText('retries_exhausted');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('retries_exhausted'), 'S5.c: gave up warnings for the document');
        _Assert.AreEqual(2, WarningTagAsInteger(GaveUpText, 'e-com.retry_limit'), StrSubstNo(_WarningTagTok, 'S5.c', 'e-com.retry_limit', GaveUpText));
        _Assert.AreEqual(2, WarningTagAsInteger(GaveUpText, 'e-com.attempts'), StrSubstNo(_WarningTagTok, 'S5.c', 'e-com.attempts', GaveUpText));
        // [THEN] one status save warning for the document gives the save error, its error code and a recorded attempt
        SaveFailedText := _EcomSentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_save_failed'), 'S5.c: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.c', SaveFailedText, 'true');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenEveryLineChangeFails_WhenJobRunsTheLine_ThenNothingIsRecordedAndTheWarningSaysSo()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
        WalletHeaderEntryNos: List of [Integer];
        RunSucceeded: Boolean;
        SaveFailedText: Text;
    begin
        // [SCENARIO] When every change of the wallet line fails, the job run ends with no error, the created wallet stays, the line keeps the values it had before the run, and the status save warning says that no attempt was recorded.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S5.d: a maximum retry count of 5, a wallet line of quantity 1 with no wallet link and no component, and every change of the line fails
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        WalletSaveFailure.SetTargetLine(EcomSalesLine);
        WalletSaveFailure.SetFailEveryModify(true);
        BindSubscription(WalletSaveFailure);

        // [WHEN] the wallet job runs the processor for the line
        SentryCapture.Start();
        RunSucceeded := RunProcessorAsJob(EcomSalesLine);
        UnbindSubscription(WalletSaveFailure);
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the document has 1 wallet and the line 1 wallet link, and the line keeps an empty status, retry count 0 and no error text
        _Assert.AreEqual(true, RunSucceeded, 'S5.d: processor run without error');
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(1, WalletHeaderEntryNos.Count(), 'S5.d: wallets of the document');
        _Assert.AreEqual(1, CountWalletLinks(EcomSalesLine), 'S5.d: wallet links of the line');
        _Assert.AreEqual(1, CountWalletsOfLine(EcomSalesLine), 'S5.d: existing wallets that the line links to');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesLine."Attr. Wallet Processing Status", 'S5.d: line status');
        _Assert.AreEqual(0, EcomSalesLine."Attr. Wallet Retry Count", 'S5.d: retry count');
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", 'S5.d: line error text');
        // [THEN] one status save warning gives the first save error, its error code and no recorded attempt
        SaveFailedText := _EcomSentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_save_failed'), 'S5.d: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.d', SaveFailedText, 'false');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFails_WhenJobRunsTheLine_ThenTheWarningPayloadIsSentAndTheScopeIsClosed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        Sentry: Codeunit "NPR Sentry";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
        RunSucceeded: Boolean;
        ScopeOpenAfterRun: Boolean;
        SaveFailedEvents: Integer;
    begin
        // [SCENARIO] When the status save fails on a job run, the run sends one Sentry payload with the status save warning and the save error, and closes the Sentry scope it opened.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S5 guard: a maximum retry count of 5, a wallet line of quantity 1 with no wallet link and no component on a new document, ecommerce warnings that are sent and not suppressed, and a status save that fails when it marks the line Processed
        SetMaxWalletRetryCount(5);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        _EcomSentrySubs.Stop();
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');
        BindSubscription(WalletSaveFailure);
        WalletSaveFailure.SetTargetLine(EcomSalesLine);

        // [WHEN] the wallet job runs the processor for the line
        SentryCapture.Start();
        RunSucceeded := RunProcessorAsJob(EcomSalesLine);
        ScopeOpenAfterRun := Sentry.HasActiveTransaction();
        SaveFailedEvents := CountExceptionEventsWithText(SentryCapture, 'status_save_failed', _SimulatedSaveFailureTok);
        UnbindSubscription(WalletSaveFailure);
        Sentry.FinalizeScope();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the run closed its Sentry scope, and exactly one exception event with the status save warning and the save error was sent by the run
        _Assert.AreEqual(true, RunSucceeded, 'S5 guard: processor run without error');
        _Assert.AreEqual(false, ScopeOpenAfterRun, 'S5 guard: Sentry scope still open after the run');
        _Assert.AreEqual(1, SaveFailedEvents, 'S5 guard: exception events sent by the run with "status_save_failed" and "Simulated status save failure"');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTwoLinesWithWalletsDisabled_WhenJobRunsEachLine_ThenOneGaveUpWarningIsSent()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstLine: Record "NPR Ecom Sales Line";
        SecondLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        GaveUpWarningsAfterFirstRun: Integer;
        GaveUpWarningsAfterSecondRun: Integer;
        GaveUpText: Text;
    begin
        // [SCENARIO] When two wallet lines of one document fail their creation step at the maximum retry count, both lines and the document go to Error and one "gave up" warning is sent for the document with the retry limit of the setup.
        _LibEcom.EnableAttractionWallets(false);
        // [GIVEN] S8.a: attraction wallets disabled, a maximum retry count of 1, and a document with wallet status Pending and two wallet lines of quantity 1 with no component, an empty status, retry count 0 and no wallet link
        SetMaxWalletRetryCount(1);
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(FirstLine, EcomSalesHeader, 'LINE-001');
        CreateWalletParentLine(SecondLine, EcomSalesHeader, 'LINE-002');

        // [WHEN] the wallet job runs the processor once for each line
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(FirstLine, false, true);
        GaveUpWarningsAfterFirstRun := _EcomSentrySubs.Attempts('retries_exhausted');
        GaveUpText := _EcomSentrySubs.GetWarningText('retries_exhausted');
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(SecondLine, false, true);
        GaveUpWarningsAfterSecondRun := _EcomSentrySubs.Attempts('retries_exhausted');
        SentryCapture.Stop();

        // [THEN] the document has no wallet, each line has no wallet link and is Error with retry count 1 and an error text, and the document wallet status is Error
        AssertFailedCreationRow('S8.a, first line', EcomSalesHeader, FirstLine, FirstLine."Attr. Wallet Processing Status"::Error, EcomSalesHeader."Attr. Wallet Processing Status"::Error);
        AssertFailedCreationRow('S8.a, second line', EcomSalesHeader, SecondLine, SecondLine."Attr. Wallet Processing Status"::Error, EcomSalesHeader."Attr. Wallet Processing Status"::Error);
        // [THEN] the run of the first line sends one "gave up" warning for the document with 1 attempt and the retry limit 1, and the run of the second line sends none
        _Assert.AreEqual(1, GaveUpWarningsAfterFirstRun, 'S8.a: gave up warnings after the run of the first line');
        _Assert.AreEqual(1, GaveUpWarningsAfterSecondRun, 'S8.a: gave up warnings after the run of the second line');
        _Assert.AreEqual(1, WarningTagAsInteger(GaveUpText, 'e-com.retry_limit'), StrSubstNo(_WarningTagTok, 'S8.a', 'e-com.retry_limit', GaveUpText));
        _Assert.AreEqual(1, WarningTagAsInteger(GaveUpText, 'e-com.attempts'), StrSubstNo(_WarningTagTok, 'S8.a', 'e-com.attempts', GaveUpText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenWalletsDisabledAndMaxRetryCountZero_WhenLineIsProcessedWithJobFlags_ThenAttemptIsCountedAndLineStaysOpen()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
    begin
        // [SCENARIO] A wallet line with no wallet link whose creation step fails on the job path stores the error text and counts the attempt, and stays open below the default maximum of 3 when the setup holds 0.
        _LibEcom.EnableAttractionWallets(false);
        // [GIVEN] S7.a: attraction wallets disabled, a maximum wallet retry count of 0 in the setup, and a wallet line of quantity 1 with no component, an empty status, retry count 0 and no wallet link, on a document with wallet status Pending
        _LibEcom.GetIncEcomSalesDocSetup(IncEcomSalesDocSetup);
        IncEcomSalesDocSetup."Max Attr. Wallet Retry Count" := 0;
        IncEcomSalesDocSetup.Modify();
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');

        // [WHEN] the processor runs for the line with job flags
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] no wallet and no wallet link exist, the line keeps an empty status with retry count 1 and an error text, and the document wallet status stays Pending
        AssertFailedCreationRow('S7.a', EcomSalesHeader, EcomSalesLine, EcomSalesLine."Attr. Wallet Processing Status"::" ", EcomSalesHeader."Attr. Wallet Processing Status"::Pending);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenWalletsDisabledAndMaxRetryCountOne_WhenLineIsProcessedWithJobFlags_ThenLineAndDocumentGoToError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
    begin
        // [SCENARIO] A wallet line with no wallet link whose creation step fails on the job path at the maximum retry count of the setup goes to Error, and so does the document.
        _LibEcom.EnableAttractionWallets(false);
        // [GIVEN] S7.b: attraction wallets disabled, a maximum wallet retry count of 1, and a wallet line of quantity 1 with no component, an empty status, retry count 0 and no wallet link, on a document with wallet status Pending
        _LibEcom.GetIncEcomSalesDocSetup(IncEcomSalesDocSetup);
        IncEcomSalesDocSetup."Max Attr. Wallet Retry Count" := 1;
        IncEcomSalesDocSetup.Modify();
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'LINE-001');

        // [WHEN] the processor runs for the line with job flags
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] no wallet and no wallet link exist, the line is in Error with retry count 1 and an error text, and the document wallet status is Error
        AssertFailedCreationRow('S7.b', EcomSalesHeader, EcomSalesLine, EcomSalesLine."Attr. Wallet Processing Status"::Error, EcomSalesHeader."Attr. Wallet Processing Status"::Error);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenComponentLineInError_WhenLineIsProcessedWithJobFlags_ThenLineAndDocumentGoToError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ComponentLine: Record "NPR Ecom Sales Line";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        WalletHeaderEntryNos: List of [Integer];
        ComponentsFailedErr: Label 'Cannot create wallet: one or more wallet virtual components failed to process. Line ID: PARENT-1.', Locked = true;
    begin
        // [SCENARIO] A wallet line with no wallet link whose component line is in Error goes to Error with the component error text and a counted attempt on the job path, and so does the document.
        _LibEcom.EnableAttractionWallets(true);
        // [GIVEN] S7.c: a wallet line of quantity 1 with external line ID PARENT-1, an empty status, retry count 0 and no wallet link, with one component line in Error, on a document with wallet status Pending
        SetupHeaderForWalletProcessing(EcomSalesHeader);
        CreateWalletParentLine(EcomSalesLine, EcomSalesHeader, 'PARENT-1');
        CreateWalletComponentLine(ComponentLine, EcomSalesHeader, EcomSalesLine."External Line ID", 'COMP-1', EcomSalesLine."Line No." + 10000);
        ComponentLine."Virtual Item Process Status" := ComponentLine."Virtual Item Process Status"::Error;
        ComponentLine.Modify();

        // [WHEN] the processor runs for the line with job flags
        SentryCapture.Start();
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(EcomSalesLine, false, true);
        SentryCapture.Stop();

        // [THEN] no wallet and no wallet link exist, the line is in Error with retry count 1 and the component error text, and the document wallet status is Error
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(0, WalletHeaderEntryNos.Count(), 'S7.c: wallets of the document');
        _Assert.AreEqual(0, CountWalletLinks(EcomSalesLine), 'S7.c: wallet links of the line');
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Error, EcomSalesLine."Attr. Wallet Processing Status", 'S7.c: line status');
        _Assert.AreEqual(1, EcomSalesLine."Attr. Wallet Retry Count", 'S7.c: retry count');
        _Assert.AreEqual(ComponentsFailedErr, EcomSalesLine."Attr. Wallet Process ErrMsg", 'S7.c: line error text');
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Error, EcomSalesHeader."Attr. Wallet Processing Status", 'S7.c: document wallet status');
    end;
    #endregion

    #region Helpers
    local procedure SetupHeaderForWalletProcessing(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        _EcomSentrySubs.Start();
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Capture Processing Status" := EcomSalesHeader."Capture Processing Status"::Processed;
        EcomSalesHeader."Attr. Wallet Processing Status" := EcomSalesHeader."Attr. Wallet Processing Status"::Pending;
        EcomSalesHeader."Attraction Wallets Exist" := true;
        EcomSalesHeader.Modify();
    end;

    local procedure CreateWalletParentLine(var EcomSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header"; ExternalLineId: Text[100])
    begin
        EcomSalesLine.Init();
        EcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesLine."Line No." := GetNextLineNo(EcomSalesHeader);
        EcomSalesLine.Type := EcomSalesLine.Type::Item;
        EcomSalesLine.Quantity := 1;
        EcomSalesLine."Unit Price" := 100;
        EcomSalesLine."Line Amount" := 100;
        EcomSalesLine."Is Attraction Wallet" := true;
        EcomSalesLine."External Line ID" := ExternalLineId;
        EcomSalesLine.Insert(true);
    end;

    local procedure GetNextLineNo(EcomSalesHeader: Record "NPR Ecom Sales Header"): Integer
    var
        ExistingLine: Record "NPR Ecom Sales Line";
    begin
        ExistingLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if ExistingLine.FindLast() then
            exit(ExistingLine."Line No." + 10000);

        exit(10000);
    end;

    local procedure CreateWalletComponentLine(var EcomSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header"; ParentExternalLineId: Text[100]; ExternalLineId: Text[100]; LineNo: Integer)
    begin
        EcomSalesLine.Init();
        EcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesLine."Line No." := LineNo;
        EcomSalesLine.Type := EcomSalesLine.Type::Item;
        EcomSalesLine.Subtype := EcomSalesLine.Subtype::Coupon;
        EcomSalesLine.Quantity := 1;
        EcomSalesLine."Unit Price" := 10;
        EcomSalesLine."Line Amount" := 10;
        EcomSalesLine."Is Attraction Wallet" := false;
        EcomSalesLine."External Line ID" := ExternalLineId;
        EcomSalesLine."Parent Ext. Line ID" := ParentExternalLineId;
        EcomSalesLine.Insert(true);
    end;

    local procedure UniqueEmail(): Text[80]
    begin
        // The wallet track commits, so rows survive between tests in a run - a per-test address keeps
        // UpdateEmailAddressOnAllWallets() in one test off the wallets created by another.
        exit(CopyStr('wallet.buyer.' + DelChr(Format(CreateGuid()), '=', '{}-') + '@test.navipartner.com', 1, 80));
    end;

    local procedure FindWalletHeaderEntryNos(EcomSalesHeader: Record "NPR Ecom Sales Header"; var WalletHeaderEntryNos: List of [Integer])
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        Clear(WalletHeaderEntryNos);
        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetRange(LinkToTableId, Database::"NPR Ecom Sales Header");
        WalletAssetHeaderRef.SetRange(LinkToSystemId, EcomSalesHeader.SystemId);
        if WalletAssetHeaderRef.FindSet() then
            repeat
                if not WalletHeaderEntryNos.Contains(WalletAssetHeaderRef.WalletHeaderEntryNo) then
                    WalletHeaderEntryNos.Add(WalletAssetHeaderRef.WalletHeaderEntryNo);
            until WalletAssetHeaderRef.Next() = 0;
    end;

    local procedure CountEmailReferences(WalletHeaderEntryNoParam: Integer; Email: Text[100]): Integer
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        FilterLooseReferences(WalletAssetHeaderRef, WalletHeaderEntryNoParam);
        WalletAssetHeaderRef.SetRange(LinkToReference, Email);
        exit(WalletAssetHeaderRef.Count());
    end;

    local procedure CountLooseReferences(WalletHeaderEntryNoParam: Integer): Integer
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        FilterLooseReferences(WalletAssetHeaderRef, WalletHeaderEntryNoParam);
        exit(WalletAssetHeaderRef.Count());
    end;

    local procedure FilterLooseReferences(var WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference"; WalletHeaderEntryNoParam: Integer)
    var
        NullGuid: Guid;
    begin
        WalletAssetHeaderRef.Reset();
        WalletAssetHeaderRef.SetRange(WalletHeaderEntryNo, WalletHeaderEntryNoParam);
        WalletAssetHeaderRef.SetRange(LinkToTableId, 0);
        WalletAssetHeaderRef.SetRange(LinkToSystemId, NullGuid);
    end;

    local procedure AddTicketToWallet(WalletEntryNo: Integer; Ticket: Record "NPR TM Ticket")
    var
        AttractionWalletFacade: Codeunit "NPR AttractionWalletFacade";
        TicketIds: List of [Guid];
    begin
        TicketIds.Add(Ticket.SystemId);
        AttractionWalletFacade.AddTicketsToWallet(WalletEntryNo, TicketIds);
    end;

    local procedure CreateLinkedWallets(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; WalletCount: Integer)
    var
        AttractionWalletFacade: Codeunit "NPR AttractionWalletFacade";
        WalletReferenceNo: Text[50];
        WalletEntryNo: Integer;
        i: Integer;
    begin
        for i := 1 to WalletCount do begin
            WalletReferenceNo := '';
            WalletEntryNo := AttractionWalletFacade.CreateWallet(CopyStr(EcomSalesLine."No.", 1, 20), CopyStr(EcomSalesLine.Description, 1, 100), WalletReferenceNo);
            AttractionWalletFacade.SetWalletReferenceNumber(WalletEntryNo, Database::"NPR Ecom Sales Header", EcomSalesHeader.SystemId, CopyStr(Format(EcomSalesHeader.RecordId()), 1, 100));
            AttractionWalletFacade.SetWalletReferenceNumber(WalletEntryNo, Database::"NPR Ecom Sales Line", EcomSalesLine.SystemId, CopyStr(Format(EcomSalesLine.RecordId()), 1, 100));
        end;
    end;

    local procedure RunProcessorWithFailedStatusSaves(Row: Text; var EcomSalesLine: Record "NPR Ecom Sales Line"; RunCount: Integer)
    var
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
        i: Integer;
        GivenRunTok: Label '%1: Given run %2 without error', Locked = true;
    begin
        BindSubscription(WalletSaveFailure);
        WalletSaveFailure.SetTargetLine(EcomSalesLine);
        for i := 1 to RunCount do begin
            EcomSalesLine.Get(EcomSalesLine.RecordId());
            _Assert.AreEqual(true, RunProcessorAsJob(EcomSalesLine), StrSubstNo(GivenRunTok, Row, i));
        end;
        UnbindSubscription(WalletSaveFailure);
        EcomSalesLine.Get(EcomSalesLine.RecordId());
    end;

    local procedure RunProcessorAsJob(var EcomSalesLine: Record "NPR Ecom Sales Line"): Boolean
    var
        WalletSaveFailure: Codeunit "NPR EcomWalletSaveFailure";
    begin
        // Codeunit.Run with a used return value needs a closed transaction; this unbound instance only runs the processor, the bound one forces the failure.
        Commit();
        exit(WalletSaveFailure.Run(EcomSalesLine));
    end;

    local procedure SetMaxWalletRetryCount(MaxRetryCount: Integer)
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
    begin
        _LibEcom.GetIncEcomSalesDocSetup(IncEcomSalesDocSetup);
        IncEcomSalesDocSetup."Max Attr. Wallet Retry Count" := MaxRetryCount;
        IncEcomSalesDocSetup.Modify();
    end;

    local procedure CreateTicketComponentLine(var TicketLine: Record "NPR Ecom Sales Line"; var Ticket: Record "NPR TM Ticket"; var EcomSalesHeader: Record "NPR Ecom Sales Header"; ParentExternalLineId: Text[100])
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        EcomCreateTicketImpl: Codeunit "NPR EcomCreateTicketImpl";
        LibTicket: Codeunit "NPR Library - Ticket Module";
    begin
        _LibEcom.CreateCapturedTicketLine(TicketLine, EcomSalesHeader, LibTicket.CreateScenario_SmokeTest());
        TicketLine."External Line ID" := 'TICKET-1';
        TicketLine."Parent Ext. Line ID" := ParentExternalLineId;
        TicketLine.Modify();

        EcomCreateTicketImpl.CreateRequestsForTicketLines(EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomCreateTicketImpl.ConfirmTickets(EcomSalesHeader);

        TicketLine.Get(TicketLine.RecordId());
        TicketLine."Virtual Item Process Status" := TicketLine."Virtual Item Process Status"::Processed;
        TicketLine.Modify();

        TicketRequest.GetBySystemId(TicketLine."Ticket Reservation Line Id");
        Ticket.SetRange("Ticket Reservation Entry No.", TicketRequest."Entry No.");
        Ticket.FindFirst();
    end;

    local procedure CountWalletLinks(EcomSalesLine: Record "NPR Ecom Sales Line"): Integer
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        WalletAssetHeaderRef.SetRange(LinkToTableId, Database::"NPR Ecom Sales Line");
        WalletAssetHeaderRef.SetRange(LinkToSystemId, EcomSalesLine.SystemId);
        exit(WalletAssetHeaderRef.Count());
    end;

    local procedure CountWalletsOfLine(EcomSalesLine: Record "NPR Ecom Sales Line"): Integer
    var
        TempWallet: Record "NPR AttractionWallet" temporary;
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        WalletMgt.BuildWalletTempBufferForLine(EcomSalesLine, TempWallet);
        exit(TempWallet.Count());
    end;

    local procedure GetFirstWalletOfLine(EcomSalesLine: Record "NPR Ecom Sales Line"): Integer
    var
        TempWallet: Record "NPR AttractionWallet" temporary;
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        WalletMgt.BuildWalletTempBufferForLine(EcomSalesLine, TempWallet);
        if TempWallet.FindFirst() then
            exit(TempWallet.EntryNo);
        exit(0);
    end;

    local procedure FindWalletsHoldingTicket(Ticket: Record "NPR TM Ticket"; var WalletEntryNos: List of [Integer])
    var
        AttractionWalletFacade: Codeunit "NPR AttractionWalletFacade";
    begin
        AttractionWalletFacade.GetWalletsHoldingTicket(Ticket.SystemId, WalletEntryNos);
    end;

    local procedure AssertStoredWalletLinksRow(Row: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var EcomSalesLine: Record "NPR Ecom Sales Line"; WalletLinkCount: Integer)
    var
        LineValueTok: Label '%1: %2 of line %3', Locked = true;
    begin
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(WalletLinkCount, CountWalletLinks(EcomSalesLine), StrSubstNo(LineValueTok, Row, 'wallet links', EcomSalesLine."Line No."));
        _Assert.AreEqual(WalletLinkCount, CountWalletsOfLine(EcomSalesLine), StrSubstNo(LineValueTok, Row, 'wallets', EcomSalesLine."Line No."));
        _Assert.AreEqual(EcomSalesLine."Attr. Wallet Processing Status"::Processed, EcomSalesLine."Attr. Wallet Processing Status", StrSubstNo(LineValueTok, Row, 'status', EcomSalesLine."Line No."));
        _Assert.AreEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", StrSubstNo(LineValueTok, Row, 'error text', EcomSalesLine."Line No."));
        _Assert.AreEqual(1, EcomSalesLine."Attr. Wallet Retry Count", StrSubstNo(LineValueTok, Row, 'retry count', EcomSalesLine."Line No."));
        _Assert.AreEqual(EcomSalesHeader."Attr. Wallet Processing Status"::Processed, EcomSalesHeader."Attr. Wallet Processing Status", Row + ': document wallet status');
    end;

    local procedure AssertStatusSaveWarningTags(Row: Text; SaveFailedText: Text; AttemptRecordedText: Text)
    begin
        _Assert.AreEqual(_SimulatedSaveFailureTok, WarningTagValue(SaveFailedText, 'error_text'), StrSubstNo(_WarningTagTok, Row, 'error_text', SaveFailedText));
        _Assert.AreEqual('Dialog', WarningTagValue(SaveFailedText, 'error_code'), StrSubstNo(_WarningTagTok, Row, 'error_code', SaveFailedText));
        _Assert.AreEqual(AttemptRecordedText, WarningTagValue(SaveFailedText, 'e-com.attempt_recorded'), StrSubstNo(_WarningTagTok, Row, 'e-com.attempt_recorded', SaveFailedText));
    end;

    // -1 when the tag is missing or not a number.
    local procedure WarningTagAsInteger(WarningText: Text; TagKey: Text) Value: Integer
    begin
        if not Evaluate(Value, WarningTagValue(WarningText, TagKey)) then
            Value := -1;
    end;

    local procedure WarningTagAsBigInteger(WarningText: Text; TagKey: Text) Value: BigInteger
    begin
        if not Evaluate(Value, WarningTagValue(WarningText, TagKey)) then
            Value := -1;
    end;

    // Each tag of a warning text is written as ", <key>=<value>", and the text ends with ")".
    local procedure WarningTagValue(WarningText: Text; TagKey: Text): Text
    var
        TagPrefix: Text;
        Rest: Text;
        TagStart: Integer;
        TagEnd: Integer;
    begin
        TagPrefix := ', ' + TagKey + '=';
        TagStart := WarningText.IndexOf(TagPrefix);
        if TagStart = 0 then
            exit('');
        Rest := CopyStr(WarningText, TagStart + StrLen(TagPrefix));
        TagEnd := Rest.IndexOf(', ');
        if TagEnd = 0 then
            exit(CopyStr(Rest, 1, StrLen(Rest) - 1));
        exit(CopyStr(Rest, 1, TagEnd - 1));
    end;

    local procedure CountExceptionEventsWithText(var SentryCapture: Codeunit "NPR Library - Sentry Capture"; Needle: Text; SecondNeedle: Text) Matches: Integer
    var
        Payload: JsonObject;
        ExceptionToken: JsonToken;
        ValuesToken: JsonToken;
        ExceptionValueToken: JsonToken;
        ExceptionTextToken: JsonToken;
        ExceptionText: Text;
        PayloadIndex: Integer;
    begin
        for PayloadIndex := 1 to SentryCapture.PayloadCount() do begin
            Clear(Payload);
            if Payload.ReadFrom(SentryCapture.GetPayload(PayloadIndex)) then
                if Payload.Get('exception', ExceptionToken) then
                    if ExceptionToken.AsObject().Get('values', ValuesToken) then
                        foreach ExceptionValueToken in ValuesToken.AsArray() do
                            if ExceptionValueToken.AsObject().Get('value', ExceptionTextToken) then begin
                                ExceptionText := ExceptionTextToken.AsValue().AsText();
                                if ExceptionText.Contains(Needle) and ExceptionText.Contains(SecondNeedle) then
                                    Matches += 1;
                            end;
        end;
    end;

    local procedure GetFirstWalletLinkHeaderEntryNo(EcomSalesLine: Record "NPR Ecom Sales Line"): Integer
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        WalletAssetHeaderRef.SetRange(LinkToTableId, Database::"NPR Ecom Sales Line");
        WalletAssetHeaderRef.SetRange(LinkToSystemId, EcomSalesLine.SystemId);
        if WalletAssetHeaderRef.FindFirst() then
            exit(WalletAssetHeaderRef.WalletHeaderEntryNo);
        exit(0);
    end;

    local procedure AssertFailedCreationRow(Row: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var EcomSalesLine: Record "NPR Ecom Sales Line"; ExpectedLineStatus: Enum "NPR EcomVirtualItemProcestatus"; ExpectedDocumentStatus: Enum "NPR EcomH_WalletProcessStatus")
    var
        WalletHeaderEntryNos: List of [Integer];
    begin
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        FindWalletHeaderEntryNos(EcomSalesHeader, WalletHeaderEntryNos);
        _Assert.AreEqual(0, WalletHeaderEntryNos.Count(), Row + ': wallets of the document');
        _Assert.AreEqual(0, CountWalletLinks(EcomSalesLine), Row + ': wallet links of the line');
        _Assert.AreEqual(ExpectedLineStatus, EcomSalesLine."Attr. Wallet Processing Status", Row + ': line status');
        _Assert.AreEqual(1, EcomSalesLine."Attr. Wallet Retry Count", Row + ': retry count');
        _Assert.AreNotEqual('', EcomSalesLine."Attr. Wallet Process ErrMsg", Row + ': line error text');
        _Assert.AreEqual(ExpectedDocumentStatus, EcomSalesHeader."Attr. Wallet Processing Status", Row + ': document wallet status');
    end;
    #endregion
}
#endif