#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 85243 "NPR Ecom Coupon Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit "Assert";
        _LibCoupon: Codeunit "NPR Library Coupon";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _LibDocApi: Codeunit "NPR Library Ecom Doc Api";
        _LibInventory: Codeunit "NPR Library - Inventory";
        _WarningTagTok: Label '%1: warning tag %2 in ''%3''', Locked = true;
        _NotContainsTok: Label '%1: ''%2'' not expected in ''%3''', Locked = true;
        _SimulatedSaveFailureTok: Label 'Simulated status save failure', Locked = true;
        _NoCouponTypeErr: Label 'Unable to identify the coupon type for ecommerce sales document line %1.', Locked = true;
        _ProcessVirtualItemQst: Label 'Are you sure you want to process the virtual item?', Locked = true;

    #region CheckIfLineCanBeProcessed — tested via EcomCreateCouponImpl.Process()
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_NotCaptured_Error()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process raises error when coupon line is not captured
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        EcomSalesLine.Captured := false;
        EcomSalesLine.Modify();

        asserterror CouponImpl.Process(EcomSalesLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_WrongSubtype_Error()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process raises error when line subtype is not Coupon
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        EcomSalesLine.Subtype := EcomSalesLine.Subtype::" ";
        EcomSalesLine.Modify();

        asserterror CouponImpl.Process(EcomSalesLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_ReturnOrder_Error()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process raises error when document type is Return Order
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        EcomSalesLine."Document Type" := EcomSalesLine."Document Type"::"Return Order";
        EcomSalesLine.Modify();

        asserterror CouponImpl.Process(EcomSalesLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_HeaderCreated_Error()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process raises error when sales document creation status is Created
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader.Modify();
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);

        asserterror CouponImpl.Process(EcomSalesLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_NoCouponType_Error()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process raises error when the item has no coupon type mapping in any setup table
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        // Create a line whose item has no NPR NpDc Iss.OnSale Setup Line or WalletCouponSetup record
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibInventory.CreateItemNo(), 1, 100);

        asserterror CouponImpl.Process(EcomSalesLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_UnsupportedModule_Error()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process raises error when the coupon type mapped to the item has an unsupported Issue Coupon Module
        _LibCoupon.CreateCouponSetup();
        _LibCoupon.CreateDiscountAmountCouponType('UNSUPPORTED', CouponType, 10);
        // CreateDiscountAmountCouponType sets Issue Coupon Module to 'DEFAULT' which is not in the supported list

        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItemForType(CouponType.Code), 1, 100);

        asserterror CouponImpl.Process(EcomSalesLine);
    end;
    #endregion

    #region HandleResponse — status updates after coupon creation attempt
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandleResponse_Success_LineStatusProcessed()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
    begin
        // [Scenario] HandleResponse with Success=true sets:
        //    - line Virtual Item Process Status to Processed
        //    - header Coupon Processing Status to Processed when all coupon lines are done
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);

        CouponProcess.HandleResponse(true, EcomSalesLine, false, '');

        EcomSalesLine.Find();
        _Assert.AreEqual(
            EcomSalesLine."Virtual Item Process Status"::Processed,
            EcomSalesLine."Virtual Item Process Status",
            'Line Virtual Item Process Status should be Processed after successful HandleResponse');

        EcomSalesHeader.Find();
        _Assert.AreEqual(
            EcomSalesHeader."Coupon Processing Status"::Processed,
            EcomSalesHeader."Coupon Processing Status",
            'Header Coupon Processing Status should be Processed when the only coupon line is processed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandleResponse_Success_MultiLine_AllProcessed_HeaderProcessed()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesLine2: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        ItemNo: Code[20];
    begin
        // [Scenario] Header Coupon Processing Status becomes Processed when all coupon lines are processed
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        ItemNo := _LibEcom.CreateEcomCouponItem(CouponType);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, ItemNo, 1, 100);
        CreateCapturedCouponLine(EcomSalesLine2, EcomSalesHeader, ItemNo, 1, 50);

        CouponProcess.HandleResponse(true, EcomSalesLine, false, '');
        CouponProcess.HandleResponse(true, EcomSalesLine2, false, '');

        EcomSalesHeader.Find();
        _Assert.AreEqual(
            EcomSalesHeader."Coupon Processing Status"::Processed,
            EcomSalesHeader."Coupon Processing Status",
            'Header Coupon Processing Status should be Processed when all coupon lines are processed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandleResponse_Success_MultiLine_OnePending_HeaderPartiallyProcessed()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesLine2: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        ItemNo: Code[20];
    begin
        // [Scenario] Header Coupon Processing Status becomes Partially Processed when only some coupon lines are processed
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        ItemNo := _LibEcom.CreateEcomCouponItem(CouponType);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, ItemNo, 1, 100);
        CreateCapturedCouponLine(EcomSalesLine2, EcomSalesHeader, ItemNo, 1, 50);

        CouponProcess.HandleResponse(true, EcomSalesLine, false, '');
        // EcomSalesLine2 remains pending (Virtual Item Process Status = blank)

        EcomSalesHeader.Find();
        _Assert.AreEqual(
            EcomSalesHeader."Coupon Processing Status"::"Partially Processed",
            EcomSalesHeader."Coupon Processing Status",
            'Header Coupon Processing Status should be Partially Processed when one coupon line is still pending');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandleResponse_Failure_BelowMaxRetry_LineStatusNotError()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        IssueErrorTok: Label 'Simulated coupon issue failure', Locked = true;
    begin
        // [Scenario] HandleResponse with failure below max retry count does not set line status to Error
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        // Default Max Virtual Item Retry Count = 3, retry count starts at 0

        CouponProcess.HandleResponse(false, EcomSalesLine, true, IssueErrorTok); // UpdateRetryCount=true; count becomes 1, below max 3

        EcomSalesLine.Find();
        _Assert.AreNotEqual(
            EcomSalesLine."Virtual Item Process Status"::Error,
            EcomSalesLine."Virtual Item Process Status",
            'Line status should not be Error when retry count is below max');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandleResponse_Failure_MaxRetryReached_LineStatusError()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        IncEcomSetup: Record "NPR Inc Ecom Sales Doc Setup";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        IssueErrorTok: Label 'Simulated coupon issue failure', Locked = true;
    begin
        // [Scenario] HandleResponse with failure at max retry count sets line and header status to Error
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);

        // Set max retry count to 1 so a single failure with UpdateRetryCount=true triggers Error
        if not IncEcomSetup.Get() then
            IncEcomSetup.Insert();
        IncEcomSetup."Max Virtual Item Retry Count" := 1;
        IncEcomSetup.Modify();

        CouponProcess.HandleResponse(false, EcomSalesLine, true, IssueErrorTok); // count becomes 1, 1 >= 1 → Error

        EcomSalesLine.Find();
        _Assert.AreEqual(
            EcomSalesLine."Virtual Item Process Status"::Error,
            EcomSalesLine."Virtual Item Process Status",
            'Line status should be Error when retry count reaches max');

        EcomSalesHeader.Find();
        _Assert.AreEqual(
            EcomSalesHeader."Coupon Processing Status"::Error,
            EcomSalesHeader."Coupon Processing Status",
            'Header Coupon Processing Status should be Error when line reaches max retries');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandleResponse_Failure_StoresErrorMessage()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        TestErrorMsg: Label 'Test coupon creation failure message', Locked = true;
    begin
        // [Scenario] HandleResponse with failure stores the given issue error text on the line
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);

        CouponProcess.HandleResponse(false, EcomSalesLine, false, TestErrorMsg);

        EcomSalesLine.Find();
        _Assert.AreEqual(TestErrorMsg, EcomSalesLine."Virtual Item Process ErrMsg", 'The issue error text passed to HandleResponse should be stored on the line after failure');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineSavedProcessed_WhenFailedAttemptIsHandled_ThenLineAndDocumentStayProcessed()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        IssueErrorTok: Label 'Simulated coupon issue failure', Locked = true;
    begin
        // [SCENARIO] A failed attempt handled for a line that another session already saved Processed leaves the line and the document as they are.
        // [GIVEN] a coupon line saved Processed with retry count 1 and no error text, on a document with coupon status Processed
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        EcomSalesLine."Virtual Item Process Status" := EcomSalesLine."Virtual Item Process Status"::Processed;
        EcomSalesLine."Virtual Item Process ErrMsg" := '';
        EcomSalesLine."Virtual Item Proc Retry Count" := 1;
        EcomSalesLine.Modify();
        EcomSalesHeader.Find();
        EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::Processed;
        EcomSalesHeader.Modify();

        // [WHEN] the failed attempt is handled with the retry count counted
        CouponProcess.HandleResponse(false, EcomSalesLine, true, IssueErrorTok);

        // [THEN] the line stays Processed with retry count 1 and no error text, and the document coupon status stays Processed
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Processed, EcomSalesLine."Virtual Item Process Status", 'Line status of a line saved Processed after a failed attempt');
        _Assert.AreEqual(1, EcomSalesLine."Virtual Item Proc Retry Count", 'Retry count of a line saved Processed after a failed attempt');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'Error text of a line saved Processed after a failed attempt');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", 'Document coupon status after a failed attempt on a line saved Processed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineWithoutDocument_WhenFailedAttemptIsHandledAtTheRetryLimit_ThenLineIsError()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        MissingHeader: Record "NPR Ecom Sales Header";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
        IssueErrorTok: Label 'Coupon issue failed on a line without a document', Locked = true;
    begin
        // [SCENARIO] A failed attempt on a line whose document does not exist runs without error and sets the line to Error.
        // [GIVEN] max retry count 1 and a captured coupon line that points to a document entry number with no document
        SetMaxVirtualItemRetryCount(1);
        MissingHeader.Init();
        MissingHeader."Entry No." := -1;
        MissingHeader."Document Type" := MissingHeader."Document Type"::Order;
        MissingHeader."External No." := 'NO-HEADER';
        _Assert.IsFalse(EcomSalesHeader.Get(MissingHeader."Entry No."), 'Precondition: no document exists for the line');
        CreateCapturedCouponLine(EcomSalesLine, MissingHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        Commit();

        // [WHEN] the failed attempt is handled with the retry count counted
        CouponProcess.HandleResponse(false, EcomSalesLine, true, IssueErrorTok);

        // [THEN] the line is Error with retry count 1 and the issue error text
        EcomSalesLine.Find();
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Error, EcomSalesLine."Virtual Item Process Status", 'Line status without a document');
        _Assert.AreEqual(1, EcomSalesLine."Virtual Item Proc Retry Count", 'Line retry count without a document');
        _Assert.AreEqual(IssueErrorTok, EcomSalesLine."Virtual Item Process ErrMsg", 'Line error text without a document');
    end;
    #endregion

    #region Coupon issuance — EcomCreateCouponImpl.Process() creates EcomSalesCouponLink records
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_ValidSetup_CouponLinkCreated()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process creates an EcomSalesCouponLink record linking the ecom document to the issued coupon
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);

        CouponImpl.Process(EcomSalesLine);

        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink."Source"::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesCouponLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        _Assert.AreEqual(1, EcomSalesCouponLink.Count(), 'One EcomSalesCouponLink record should be created for a qty-1 coupon line');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CouponProcess_Qty3_ThreeCouponLinksCreated()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] Process creates one EcomSalesCouponLink record per coupon quantity unit
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 3, 50);

        CouponImpl.Process(EcomSalesLine);

        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink."Source"::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesCouponLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        _Assert.AreEqual(3, EcomSalesCouponLink.Count(), 'Three EcomSalesCouponLink records should be created for a qty-3 coupon line');
    end;
    #endregion

    #region GET issuedAssets — end-to-end resolvability
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GetSalesDocument_IssuedAssets_CouponIdResolvesToRealCoupon()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        // [Scenario] A processed qty=1 coupon line issues a coupon + link row. The GET response must emit
        // that coupon under salesDocumentLines[].issuedAssets[], and the emitted id must round-trip:
        // GetBySystemId resolves it to a real coupon whose referenceNo matches. Guards the hoisted per-doc
        // coupon link buffer path (LoadDocCouponLinks + the in-memory per-line filter) end-to-end.
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        CouponImpl.Process(EcomSalesLine);

        // [When] the document is read back as Get V2 and as Get V3 build it
        // [Then] each version has exactly one line with exactly one issued asset, the coupon
        AssertOneIssuedCoupon(_LibDocApi.GetSalesDocumentTextV2(EcomSalesHeader), '(Get V2)');
        AssertOneIssuedCoupon(_LibDocApi.GetSalesDocumentTextV3(EcomSalesHeader), '(Get V3)');
    end;
    #endregion

    #region Archived coupons stay on the ecommerce document
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ArchivedCoupon_StillListedOnDocumentWithSameId()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        NpDcArchCoupon: Record "NPR NpDc Arch. Coupon";
        TempCoupon: Record "NPR NpDc Coupon" temporary;
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        EcomCreateVchrImpl: Codeunit "NPR EcomCreateVchrImpl";
        CouponSystemIds: List of [Guid];
        ReferenceNos: List of [Text];
    begin
        // [GIVEN] a processed coupon line whose coupon is then archived from the coupon card
        CreateProcessedCouponDocument(EcomSalesHeader, EcomSalesLine, CouponType, 1);
        ArchiveDocumentCoupons(EcomSalesHeader, CouponSystemIds, ReferenceNos);

        // [WHEN] the document's coupons are looked up
        CouponImpl.BuildCouponTempBufferForDoc(EcomSalesHeader, TempCoupon);

        // [THEN] the archived coupon is still listed, with the id it had before it was archived, marked as archived
        _Assert.AreEqual(1, TempCoupon.Count(), 'An archived coupon must still be listed on the ecommerce document that issued it.');
        TempCoupon.FindFirst();
        _Assert.AreEqual(CouponSystemIds.Get(1), TempCoupon.SystemId, 'The listed archived coupon must keep the id the coupon had before it was archived.');
        _Assert.AreEqual(ReferenceNos.Get(1), TempCoupon."Reference No.", 'The listed archived coupon must show its reference number.');
        _Assert.IsTrue(EcomCreateVchrImpl.IsArchivedTempDescription(TempCoupon.Description), 'The listed archived coupon must be marked as archived.');
        _Assert.IsTrue(NpDcArchCoupon.GetBySystemId(CouponSystemIds.Get(1)), 'Archiving must keep the coupon''s SystemId on the archived coupon.');

        // [THEN] GET V2 and V3 still return it as an issued asset
        AssertOneIssuedCoupon(_LibDocApi.GetSalesDocumentTextV2(EcomSalesHeader), '(Get V2, archived coupon)');
        AssertOneIssuedCoupon(_LibDocApi.GetSalesDocumentTextV3(EcomSalesHeader), '(Get V3, archived coupon)');
    end;
    #endregion

    #region Processor retry — coupon links decide whether a run issues coupons
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenItemWithTwoCouponTypes_WhenLineIsProcessed_ThenBothTypesAreIssuedOnce()
    var
        FirstCouponType: Record "NPR NpDc Coupon Type";
        SecondCouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        OtherEcomSalesLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        ItemNo: Code[20];
    begin
        // [SCENARIO] A line with no coupon link on an item with two coupon types gets the line quantity of coupons of each type, also when another line of the document has coupon links, and the line and the document become Processed.
        // [GIVEN] S1.a: an item with two enabled coupon types issued on ecom sale, a captured line of quantity 2 with no coupon link, and on the same document a Processed coupon line with 2 coupon links
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        ItemNo := _LibEcom.CreateEcomCouponItem(FirstCouponType);
        _LibEcom.AddEcomCouponTypeToItem(ItemNo, SecondCouponType);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, ItemNo, 2, 100);
        CreateCapturedCouponLine(OtherEcomSalesLine, EcomSalesHeader, ItemNo, 1, 100);
        OtherEcomSalesLine."Virtual Item Process Status" := OtherEcomSalesLine."Virtual Item Process Status"::Processed;
        OtherEcomSalesLine.Modify();
        InsertCouponLink(EcomSalesHeader, OtherEcomSalesLine);
        InsertCouponLink(EcomSalesHeader, OtherEcomSalesLine);

        // [WHEN] the coupon job runs the processor for the line
        SentryCapture.Start();
        RunProcessorAsJob(EcomSalesLine);
        SentryCapture.Stop();

        // [THEN] 2 coupons of each type and 4 coupon links exist for the line, the other line keeps its 2 coupon links, the line is Processed with no error text, and the document coupon status is Processed
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(2, CountCouponsOfType(FirstCouponType.Code), 'S1.a: coupons of type A');
        _Assert.AreEqual(2, CountCouponsOfType(SecondCouponType.Code), 'S1.a: coupons of type B');
        _Assert.AreEqual(4, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S1.a: coupon links');
        _Assert.AreEqual(2, CountCouponLinks(EcomSalesHeader, OtherEcomSalesLine), 'S1.a: coupon links of the other line');
        _Assert.AreEqual(2, CountLinkedCouponsOfType(EcomSalesHeader, EcomSalesLine, FirstCouponType.Code), 'S1.a: distinct type A coupons that the links point to');
        _Assert.AreEqual(2, CountLinkedCouponsOfType(EcomSalesHeader, EcomSalesLine, SecondCouponType.Code), 'S1.a: distinct type B coupons that the links point to');
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Processed, EcomSalesLine."Virtual Item Process Status", 'S1.a: line status');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'S1.a: line error text');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", 'S1.a: document coupon status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenOneTypeIssuedThreeTimesAndStatusNotSaved_WhenLineIsProcessedAgain_ThenNoCouponIsAdded()
    var
        OneCouponType: Record "NPR NpDc Coupon Type";
        OneTypeHeader: Record "NPR Ecom Sales Header";
        OneTypeLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        Attempt: Integer;
        RunSucceeded: Boolean;
    begin
        // [SCENARIO] A line of one coupon type whose issue step ran three times while its status save never ran completes on the next job run with its 2 coupons, retry count 1 and no count error.
        // [GIVEN] S2.a: a captured line of quantity 2 with one coupon type, whose issue step ran three times and whose status save never ran
        _LibEcom.CreateEcomSalesHeader(OneTypeHeader);
        CreateCapturedCouponLine(OneTypeLine, OneTypeHeader, _LibEcom.CreateEcomCouponItem(OneCouponType), 2, 100);
        SentryCapture.Start();
        SentrySubs.Start();
        for Attempt := 1 to 3 do
            CouponImpl.Process(OneTypeLine);

        // [WHEN] the coupon job runs the processor for the line with one coupon type
        RunSucceeded := RunProcessorAsJob(OneTypeLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the line keeps its 2 coupons and 2 coupon links, is Processed with no error text and retry count 1, the document is Processed, and no count error is sent in the issue steps or the run
        _Assert.AreEqual(true, RunSucceeded, 'S2.a: processor run without error');
        OneTypeLine.Find();
        OneTypeHeader.Find();
        _Assert.AreEqual(2, CountCouponsOfType(OneCouponType.Code), 'S2.a: coupons');
        _Assert.AreEqual(2, CountCouponLinks(OneTypeHeader, OneTypeLine), 'S2.a: coupon links');
        _Assert.AreEqual(OneTypeLine."Virtual Item Process Status"::Processed, OneTypeLine."Virtual Item Process Status", 'S2.a: line status');
        _Assert.AreEqual('', OneTypeLine."Virtual Item Process ErrMsg", 'S2.a: line error text');
        _Assert.AreEqual(1, OneTypeLine."Virtual Item Proc Retry Count", 'S2.a: retry count');
        _Assert.AreEqual(OneTypeHeader."Coupon Processing Status"::Processed, OneTypeHeader."Coupon Processing Status", 'S2.a: document coupon status');
        _Assert.AreEqual(0, SentrySubs.Attempts('link_count_mismatch'), 'S2.a: count error warnings');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTwoTypesIssuedAndStatusNotSaved_WhenLineIsProcessedAgain_ThenNoCouponIsAdded()
    var
        FirstCouponType: Record "NPR NpDc Coupon Type";
        SecondCouponType: Record "NPR NpDc Coupon Type";
        TwoTypesHeader: Record "NPR Ecom Sales Header";
        TwoTypesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        TwoTypesItemNo: Code[20];
        RunSucceeded: Boolean;
    begin
        // [SCENARIO] A line of two coupon types whose issue step ran once while its status save never ran completes on the next job run with no new coupon and no count error.
        // [GIVEN] S2.b: a captured line of quantity 2 with two coupon types, whose issue step ran once and whose status save never ran
        _LibEcom.CreateEcomSalesHeader(TwoTypesHeader);
        TwoTypesItemNo := _LibEcom.CreateEcomCouponItem(FirstCouponType);
        _LibEcom.AddEcomCouponTypeToItem(TwoTypesItemNo, SecondCouponType);
        CreateCapturedCouponLine(TwoTypesLine, TwoTypesHeader, TwoTypesItemNo, 2, 100);
        CouponImpl.Process(TwoTypesLine);

        // [WHEN] the coupon job runs the processor for the line with two coupon types
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsJob(TwoTypesLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the line keeps 2 coupons of each type and 4 coupon links, is Processed with no error text, the document is Processed, and no count error is sent
        _Assert.AreEqual(true, RunSucceeded, 'S2.b: processor run without error');
        TwoTypesLine.Find();
        TwoTypesHeader.Find();
        _Assert.AreEqual(2, CountCouponsOfType(FirstCouponType.Code), 'S2.b: coupons of type A');
        _Assert.AreEqual(2, CountCouponsOfType(SecondCouponType.Code), 'S2.b: coupons of type B');
        _Assert.AreEqual(4, CountCouponLinks(TwoTypesHeader, TwoTypesLine), 'S2.b: coupon links');
        _Assert.AreEqual(TwoTypesLine."Virtual Item Process Status"::Processed, TwoTypesLine."Virtual Item Process Status", 'S2.b: line status');
        _Assert.AreEqual('', TwoTypesLine."Virtual Item Process ErrMsg", 'S2.b: line error text');
        _Assert.AreEqual(TwoTypesHeader."Coupon Processing Status"::Processed, TwoTypesHeader."Coupon Processing Status", 'S2.b: document coupon status');
        _Assert.AreEqual(0, SentrySubs.Attempts('link_count_mismatch'), 'S2.b: count error warnings');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenCouponTypeDisabledAfterIssue_WhenLineIsProcessedAgain_ThenLineCompletesWithNoCountError()
    var
        DisabledCouponType: Record "NPR NpDc Coupon Type";
        DisabledTypeHeader: Record "NPR Ecom Sales Header";
        DisabledTypeLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        RunSucceeded: Boolean;
    begin
        // [SCENARIO] A line with coupon links completes with no error text and no count error when its only coupon type was disabled after the coupons were issued.
        // [GIVEN] S2.f: a captured line of quantity 2 whose issue step created 2 coupons, after which its only coupon type was disabled
        _LibEcom.CreateEcomSalesHeader(DisabledTypeHeader);
        CreateCapturedCouponLine(DisabledTypeLine, DisabledTypeHeader, _LibEcom.CreateEcomCouponItem(DisabledCouponType), 2, 100);
        CouponImpl.Process(DisabledTypeLine);
        DisabledCouponType.Find();
        DisabledCouponType.Enabled := false;
        DisabledCouponType.Modify();

        // [WHEN] the coupon job runs the processor for the line whose coupon type was disabled
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsJob(DisabledTypeLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the line keeps its 2 coupons and 2 coupon links, is Processed with no error text, the document is Processed, and no count error is sent
        _Assert.AreEqual(true, RunSucceeded, 'S2.f: processor run without error');
        DisabledTypeLine.Find();
        DisabledTypeHeader.Find();
        _Assert.AreEqual(DisabledTypeHeader."Coupon Processing Status"::Processed, DisabledTypeHeader."Coupon Processing Status", 'S2.f: document coupon status');
        _Assert.AreEqual(2, CountCouponsOfType(DisabledCouponType.Code), 'S2.f: coupons');
        _Assert.AreEqual(2, CountCouponLinks(DisabledTypeHeader, DisabledTypeLine), 'S2.f: coupon links');
        _Assert.AreEqual(DisabledTypeLine."Virtual Item Process Status"::Processed, DisabledTypeLine."Virtual Item Process Status", 'S2.f: line status');
        _Assert.AreEqual('', DisabledTypeLine."Virtual Item Process ErrMsg", 'S2.f: line error text');
        _Assert.AreEqual(0, SentrySubs.Attempts('link_count_mismatch'), 'S2.f: count error warnings');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenUnsupportedCouponTypeAddedAfterIssue_WhenLineIsProcessedAgain_ThenLineCompletesWithNoCountError()
    var
        IssuedCouponType: Record "NPR NpDc Coupon Type";
        UnsupportedCouponType: Record "NPR NpDc Coupon Type";
        UnsupportedTypeHeader: Record "NPR Ecom Sales Header";
        UnsupportedTypeLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        ItemNo: Code[20];
        UnsupportedTypeCouponsBefore: Integer;
        RunSucceeded: Boolean;
    begin
        // [SCENARIO] A line with coupon links completes with no new coupon, no error text and no count error when a coupon type with an unsupported issue method was added to its item after the coupons were issued.
        // [GIVEN] S2.g: a captured line of quantity 2 whose issue step created 2 coupons of type A, after which a type B with an unsupported issue method was added to the item
        _LibEcom.CreateEcomSalesHeader(UnsupportedTypeHeader);
        ItemNo := _LibEcom.CreateEcomCouponItem(IssuedCouponType);
        CreateCapturedCouponLine(UnsupportedTypeLine, UnsupportedTypeHeader, ItemNo, 2, 100);
        CouponImpl.Process(UnsupportedTypeLine);
        _LibCoupon.CreateDiscountAmountCouponType('UNSUPPORTED', UnsupportedCouponType, 10);
        _LibEcom.CreateEcomCouponLine(UnsupportedCouponType.Code, ItemNo);
        UnsupportedTypeCouponsBefore := CountCouponsOfType(UnsupportedCouponType.Code);

        // [WHEN] the coupon job runs the processor for the line whose item got the unsupported coupon type
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsJob(UnsupportedTypeLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the line keeps its 2 coupons and 2 coupon links, no coupon of type B is added, the line is Processed with no error text, the document is Processed, and no count error is sent
        _Assert.AreEqual(true, RunSucceeded, 'S2.g: processor run without error');
        UnsupportedTypeLine.Find();
        UnsupportedTypeHeader.Find();
        _Assert.AreEqual(2, CountCouponsOfType(IssuedCouponType.Code), 'S2.g: coupons of type A');
        _Assert.AreEqual(UnsupportedTypeCouponsBefore, CountCouponsOfType(UnsupportedCouponType.Code), 'S2.g: coupons of type B');
        _Assert.AreEqual(UnsupportedTypeHeader."Coupon Processing Status"::Processed, UnsupportedTypeHeader."Coupon Processing Status", 'S2.g: document coupon status');
        _Assert.AreEqual(2, CountCouponLinks(UnsupportedTypeHeader, UnsupportedTypeLine), 'S2.g: coupon links');
        _Assert.AreEqual(UnsupportedTypeLine."Virtual Item Process Status"::Processed, UnsupportedTypeLine."Virtual Item Process Status", 'S2.g: line status');
        _Assert.AreEqual('', UnsupportedTypeLine."Virtual Item Process ErrMsg", 'S2.g: line error text');
        _Assert.AreEqual(0, SentrySubs.Attempts('link_count_mismatch'), 'S2.g: count error warnings');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLinksEqualToExpectedSavedBeforeIssue_WhenLineIsProcessed_ThenNoCouponIsIssuedAndNoCountError()
    var
        EqualCouponType: Record "NPR NpDc Coupon Type";
        EqualHeader: Record "NPR Ecom Sales Header";
        EqualLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        RunSucceeded: Boolean;
    begin
        // [SCENARIO] A line whose 2 coupon links were stored before this session issues nothing gets no coupon, becomes Processed with retry count 1, and sends no count error.
        // [GIVEN] S2.d: a captured line of quantity 2 with one coupon type, with 2 coupon links stored by hand and no coupon issued
        CreateLineWithStoredCouponLinks(EqualHeader, EqualLine, EqualCouponType, 2);

        // [WHEN] the coupon job runs the processor for the line with 2 coupon links
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsJob(EqualLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, no coupon is issued, the 2 coupon links stay, the line is Processed with no error text and retry count 1, the document is Processed, and no count error is sent
        _Assert.AreEqual(true, RunSucceeded, 'S2.d: processor run without error');
        EqualLine.Find();
        EqualHeader.Find();
        _Assert.AreEqual(0, CountCouponsOfType(EqualCouponType.Code), 'S2.d: coupons');
        _Assert.AreEqual(2, CountCouponLinks(EqualHeader, EqualLine), 'S2.d: coupon links');
        _Assert.AreEqual(EqualLine."Virtual Item Process Status"::Processed, EqualLine."Virtual Item Process Status", 'S2.d: line status');
        _Assert.AreEqual('', EqualLine."Virtual Item Process ErrMsg", 'S2.d: line error text');
        _Assert.AreEqual(1, EqualLine."Virtual Item Proc Retry Count", 'S2.d: retry count');
        _Assert.AreEqual(EqualHeader."Coupon Processing Status"::Processed, EqualHeader."Coupon Processing Status", 'S2.d: document coupon status');
        _Assert.AreEqual(0, SentrySubs.Attempts('link_count_mismatch'), 'S2.d: count error warnings');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenMoreLinksThanExpectedSavedBeforeIssue_WhenLineIsProcessed_ThenNoCouponIsIssuedAndCountErrorReachesSentry()
    var
        MoreCouponType: Record "NPR NpDc Coupon Type";
        MoreHeader: Record "NPR Ecom Sales Header";
        MoreLine: Record "NPR Ecom Sales Line";
        SecondMoreLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        ItemNo: Code[20];
        FirstRunSucceeded: Boolean;
        SecondRunSucceeded: Boolean;
        CountErrorText: Text;
    begin
        // [SCENARIO] Two lines of one document whose 4 coupon links each were stored before this session issue nothing, become Processed, and send one count error for the document with found 4 and expected 2.
        // [GIVEN] S4.a: a document with two captured lines of quantity 2 with one coupon type, each with 4 coupon links stored by hand and no coupon issued
        _LibEcom.CreateEcomSalesHeader(MoreHeader);
        ItemNo := _LibEcom.CreateEcomCouponItem(MoreCouponType);
        CreateCapturedCouponLine(MoreLine, MoreHeader, ItemNo, 2, 100);
        CreateCapturedCouponLine(SecondMoreLine, MoreHeader, ItemNo, 2, 100);
        InsertCouponLinks(MoreHeader, MoreLine, 4);
        InsertCouponLinks(MoreHeader, SecondMoreLine, 4);

        // [WHEN] the coupon job runs the processor once for each line with 4 coupon links
        SentryCapture.Start();
        SentrySubs.Start();
        FirstRunSucceeded := RunProcessorAsJob(MoreLine);
        SecondRunSucceeded := RunProcessorAsJob(SecondMoreLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] both runs end with no error, no coupon is issued, each line keeps its 4 coupon links and is Processed with no error text, and the document is Processed
        _Assert.AreEqual(true, FirstRunSucceeded, 'S4.a: processor run of the first line without error');
        _Assert.AreEqual(true, SecondRunSucceeded, 'S4.a: processor run of the second line without error');
        AssertStoredLinksRow('S4.a', MoreHeader, MoreLine, MoreCouponType, 4);
        AssertStoredLinksRow('S4.a', MoreHeader, SecondMoreLine, MoreCouponType, 4);
        // [THEN] one count error is sent for the document, for the first line, with found 4 and expected 2
        CountErrorText := SentrySubs.GetWarningText('link_count_mismatch');
        _Assert.AreEqual(1, SentrySubs.Attempts('link_count_mismatch'), 'S4.a: count error warnings for the document');
        _Assert.AreEqual(MoreHeader."Entry No.", WarningTagAsBigInteger(CountErrorText, 'e-com.entry_no'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.entry_no', CountErrorText));
        _Assert.AreEqual(MoreLine."Line No.", WarningTagAsInteger(CountErrorText, 'e-com.line_no'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.line_no', CountErrorText));
        _Assert.AreEqual(4, WarningTagAsInteger(CountErrorText, 'e-com.link_count'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.link_count', CountErrorText));
        _Assert.AreEqual(2, WarningTagAsInteger(CountErrorText, 'e-com.expected_count'), StrSubstNo(_WarningTagTok, 'S4.a', 'e-com.expected_count', CountErrorText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenFewerLinksThanExpectedSavedBeforeIssue_WhenLineIsProcessed_ThenNoCouponIsIssuedAndCountErrorReachesSentry()
    var
        FewerCouponType: Record "NPR NpDc Coupon Type";
        FewerHeader: Record "NPR Ecom Sales Header";
        FewerLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        RunSucceeded: Boolean;
        CountErrorText: Text;
    begin
        // [SCENARIO] A line whose 1 coupon link was stored before this session issues nothing gets no coupon, becomes Processed, and sends one count error with found 1 and expected 2.
        // [GIVEN] S4.b: a captured line of quantity 2 with one coupon type, with 1 coupon link stored by hand and no coupon issued
        CreateLineWithStoredCouponLinks(FewerHeader, FewerLine, FewerCouponType, 1);

        // [WHEN] the coupon job runs the processor for the line with 1 coupon link
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsJob(FewerLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, no coupon is issued, the 1 coupon link stays, the line is Processed with no error text, and the document is Processed
        _Assert.AreEqual(true, RunSucceeded, 'S4.b: processor run without error');
        AssertStoredLinksRow('S4.b', FewerHeader, FewerLine, FewerCouponType, 1);
        // [THEN] one count error is sent for the line with found 1 and expected 2
        CountErrorText := SentrySubs.GetWarningText('link_count_mismatch');
        _Assert.AreEqual(1, SentrySubs.Attempts('link_count_mismatch'), 'S4.b: count error warnings for the document');
        _Assert.AreEqual(FewerHeader."Entry No.", WarningTagAsBigInteger(CountErrorText, 'e-com.entry_no'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.entry_no', CountErrorText));
        _Assert.AreEqual(FewerLine."Line No.", WarningTagAsInteger(CountErrorText, 'e-com.line_no'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.line_no', CountErrorText));
        _Assert.AreEqual(1, WarningTagAsInteger(CountErrorText, 'e-com.link_count'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.link_count', CountErrorText));
        _Assert.AreEqual(2, WarningTagAsInteger(CountErrorText, 'e-com.expected_count'), StrSubstNo(_WarningTagTok, 'S4.b', 'e-com.expected_count', CountErrorText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineInErrorWithIssuedCoupons_WhenUserProcessesLine_ThenLineCompletes()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        RunSucceeded: Boolean;
    begin
        // [SCENARIO] A line in Error whose coupons were already issued completes with no new coupon when a user processes it, and its retry count stays.
        // [GIVEN] S2.e: a captured line of quantity 2 whose issue step created 2 coupons, then set to Error with an error text and retry count 3, on a document with coupon status Error
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 2, 100);
        CouponImpl.Process(EcomSalesLine);
        EcomSalesLine."Virtual Item Process Status" := EcomSalesLine."Virtual Item Process Status"::Error;
        EcomSalesLine."Virtual Item Process ErrMsg" := 'Earlier coupon processing failure';
        EcomSalesLine."Virtual Item Proc Retry Count" := 3;
        EcomSalesLine.Modify();
        EcomSalesHeader.Find();
        EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::Error;
        EcomSalesHeader.Modify();

        // [WHEN] a user runs "Process Virtual Item" for the line
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsUserAction(EcomSalesLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the line keeps its 2 coupons and 2 coupon links, is Processed with no error text and retry count 3, the document coupon status is Processed, and no count error is sent
        _Assert.AreEqual(true, RunSucceeded, 'S2.e: processor run without error');
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(0, SentrySubs.Attempts('link_count_mismatch'), 'S2.e: count error warnings');
        _Assert.AreEqual(2, CountCouponsOfType(CouponType.Code), 'S2.e: coupons');
        _Assert.AreEqual(2, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S2.e: coupon links');
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Processed, EcomSalesLine."Virtual Item Process Status", 'S2.e: line status');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'S2.e: line error text');
        _Assert.AreEqual(3, EcomSalesLine."Virtual Item Proc Retry Count", 'S2.e: retry count');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", 'S2.e: document coupon status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineProcessedByAnotherSession_WhenLineIsProcessed_ThenNothingChanges()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        StaleEcomSalesLine: Record "NPR Ecom Sales Line";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Success: Boolean;
    begin
        // [SCENARIO] A run for a line that another session already saved as Processed changes nothing and gives the caller no error, also when the document is already a sales order.
        // [GIVEN] a maximum virtual item retry count of 1
        _LibEcom.GetIncEcomSalesDocSetup(IncEcomSalesDocSetup);
        IncEcomSalesDocSetup."Max Virtual Item Retry Count" := 1;
        IncEcomSalesDocSetup.Modify();
        // [GIVEN] S3.b: a line of quantity 2 with 2 issued coupons that the caller read with an empty status, then saved Processed by another session with no error text and retry count 1, on a document with coupon status Processed that is already a sales order
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 2, 100);
        CouponImpl.Process(EcomSalesLine);
        StaleEcomSalesLine := EcomSalesLine;
        EcomSalesLine."Virtual Item Process Status" := EcomSalesLine."Virtual Item Process Status"::Processed;
        EcomSalesLine."Virtual Item Process ErrMsg" := '';
        EcomSalesLine."Virtual Item Proc Retry Count" := 1;
        EcomSalesLine.Modify();
        EcomSalesHeader.Find();
        EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::Processed;
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader.Modify();

        // [WHEN] the coupon job runs the processor for the line it read before the other session finished
        SentryCapture.Start();
        Success := RunProcessorAsJob(StaleEcomSalesLine);
        SentryCapture.Stop();

        // [THEN] the caller gets no error, and the coupons, coupon links, line values and document values are unchanged
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(true, Success, 'S3.b: processor run without error');
        _Assert.AreEqual(2, CountCouponsOfType(CouponType.Code), 'S3.b: coupons');
        _Assert.AreEqual(2, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S3.b: coupon links');
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Processed, EcomSalesLine."Virtual Item Process Status", 'S3.b: line status');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'S3.b: line error text');
        _Assert.AreEqual(1, EcomSalesLine."Virtual Item Proc Retry Count", 'S3.b: retry count');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", 'S3.b: document coupon status');
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'S3.b: document creation status');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineProcessedByAnotherSessionBeforeSalesOrder_WhenLineIsProcessed_ThenNothingChanges()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        StaleEcomSalesLine: Record "NPR Ecom Sales Line";
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
    begin
        // [SCENARIO] A job run for a line that another session already saved as Processed, on a document that is not yet a sales order, issues no coupon and does not count an attempt.
        // [GIVEN] a line of quantity 2 with 2 issued coupons that the caller read with an empty status, then saved Processed by another session with no error text and retry count 1, on a document with coupon status Processed that is not yet a sales order
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 2, 100);
        CouponImpl.Process(EcomSalesLine);
        StaleEcomSalesLine := EcomSalesLine;
        EcomSalesLine."Virtual Item Process Status" := EcomSalesLine."Virtual Item Process Status"::Processed;
        EcomSalesLine."Virtual Item Process ErrMsg" := '';
        EcomSalesLine."Virtual Item Proc Retry Count" := 1;
        EcomSalesLine.Modify();
        EcomSalesHeader.Find();
        EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::Processed;
        EcomSalesHeader.Modify();

        // [WHEN] the coupon job runs the processor for the line it read before the other session finished
        SentryCapture.Start();
        RunProcessorAsJob(StaleEcomSalesLine);
        SentryCapture.Stop();

        // [THEN] the line stays Processed with no error text and retry count 1, no coupon or coupon link is added, and the document coupon status stays Processed
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Processed, EcomSalesLine."Virtual Item Process Status", 'Line status of a line saved Processed before the sales order');
        _Assert.AreEqual(1, EcomSalesLine."Virtual Item Proc Retry Count", 'Retry count of a line saved Processed before the sales order');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'Error text of a line saved Processed before the sales order');
        _Assert.AreEqual(2, CountCouponsOfType(CouponType.Code), 'Coupons of a line saved Processed before the sales order');
        _Assert.AreEqual(2, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'Coupon links of a line saved Processed before the sales order');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", 'Document coupon status of a line saved Processed before the sales order');
    end;
    #endregion

    #region Failed attempts — recorded attempts, warnings once per document, and the error of "Process Virtual Item"
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFailsOnTwoLines_WhenJobRunsEachLineTwice_ThenEachAttemptIsRecordedAndOneWarningIsSent()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstLine: Record "NPR Ecom Sales Line";
        SecondLine: Record "NPR Ecom Sales Line";
        CouponSaveFailure: Codeunit "NPR EcomCouponSaveFailure";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        ItemNo: Code[20];
        FirstLineFirstRunSucceeded: Boolean;
        SecondLineFirstRunSucceeded: Boolean;
        FirstLineSecondRunSucceeded: Boolean;
        SecondLineSecondRunSucceeded: Boolean;
        SaveFailedText: Text;
    begin
        // [SCENARIO] When the status save fails on every job run of two coupon lines of one document, each run ends with no error and records its attempt with the save error, the coupons stay, and one status save warning is sent for the document.
        // [GIVEN] S5.a: a maximum retry count of 5, a document with two captured coupon lines of quantity 1 with one coupon type and no coupon link, and a status save that fails when it marks a line Processed
        SetMaxVirtualItemRetryCount(5);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        ItemNo := _LibEcom.CreateEcomCouponItem(CouponType);
        CreateCapturedCouponLine(FirstLine, EcomSalesHeader, ItemNo, 1, 100);
        CreateCapturedCouponLine(SecondLine, EcomSalesHeader, ItemNo, 1, 100);
        BindSubscription(CouponSaveFailure);

        // [WHEN] the coupon job runs the processor two times for each line
        SentryCapture.Start();
        SentrySubs.Start();
        FirstLineFirstRunSucceeded := RunProcessorAsJob(FirstLine);
        SecondLineFirstRunSucceeded := RunProcessorAsJob(SecondLine);
        FirstLineSecondRunSucceeded := RunProcessorAsJob(FirstLine);
        SecondLineSecondRunSucceeded := RunProcessorAsJob(SecondLine);
        UnbindSubscription(CouponSaveFailure);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] each run ends with no error, 2 coupons exist with 1 coupon link for each line, each line has an empty status, retry count 2 and the save error as error text, and the document coupon status is not Error
        _Assert.AreEqual(true, FirstLineFirstRunSucceeded, 'S5.a: first run of the first line without error');
        _Assert.AreEqual(true, SecondLineFirstRunSucceeded, 'S5.a: first run of the second line without error');
        _Assert.AreEqual(true, FirstLineSecondRunSucceeded, 'S5.a: second run of the first line without error');
        _Assert.AreEqual(true, SecondLineSecondRunSucceeded, 'S5.a: second run of the second line without error');
        FirstLine.Find();
        SecondLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(2, CountCouponsOfType(CouponType.Code), 'S5.a: coupons');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, FirstLine), 'S5.a: coupon links of the first line');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, SecondLine), 'S5.a: coupon links of the second line');
        _Assert.AreEqual(FirstLine."Virtual Item Process Status"::" ", FirstLine."Virtual Item Process Status", 'S5.a: status of the first line');
        _Assert.AreEqual(2, FirstLine."Virtual Item Proc Retry Count", 'S5.a: retry count of the first line');
        _Assert.AreEqual(_SimulatedSaveFailureTok, FirstLine."Virtual Item Process ErrMsg", 'S5.a: error text of the first line');
        _Assert.AreEqual(SecondLine."Virtual Item Process Status"::" ", SecondLine."Virtual Item Process Status", 'S5.a: status of the second line');
        _Assert.AreEqual(2, SecondLine."Virtual Item Proc Retry Count", 'S5.a: retry count of the second line');
        _Assert.AreEqual(_SimulatedSaveFailureTok, SecondLine."Virtual Item Process ErrMsg", 'S5.a: error text of the second line');
        _Assert.AreNotEqual(EcomSalesHeader."Coupon Processing Status"::Error, EcomSalesHeader."Coupon Processing Status", 'S5.a: document coupon status');
        // [THEN] one status save warning is sent for the document, with the save error, its error code and a recorded attempt
        SaveFailedText := SentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, SentrySubs.Attempts('status_save_failed'), 'S5.a: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.a', SaveFailedText, 'true');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFailsEveryTime_WhenJobReachesTheRetryLimit_ThenLineAndDocumentGoToErrorAndGaveUpIsSentOnce()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponSaveFailure: Codeunit "NPR EcomCouponSaveFailure";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        FirstRunSucceeded: Boolean;
        SecondRunSucceeded: Boolean;
        GaveUpText: Text;
        SaveFailedText: Text;
    begin
        // [SCENARIO] When the status save fails on every job run, the run that reaches the maximum retry count sets the line and the document to Error, and one "gave up" warning gives the attempts of the line and the retry limit of the setup.
        // [GIVEN] S5.b: a maximum retry count of 2, a captured coupon line of quantity 1 with one coupon type and no coupon link, and a status save that fails when it marks the line Processed
        SetMaxVirtualItemRetryCount(2);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        BindSubscription(CouponSaveFailure);

        // [WHEN] the coupon job runs the processor two times for the line
        SentryCapture.Start();
        SentrySubs.Start();
        FirstRunSucceeded := RunProcessorAsJob(EcomSalesLine);
        SecondRunSucceeded := RunProcessorAsJob(EcomSalesLine);
        UnbindSubscription(CouponSaveFailure);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] both runs end with no error, the line is Error with retry count 2 and the save error as error text, the document coupon status is Error, and 1 coupon with 1 coupon link exists
        _Assert.AreEqual(true, FirstRunSucceeded, 'S5.b: first run without error');
        _Assert.AreEqual(true, SecondRunSucceeded, 'S5.b: second run without error');
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Error, EcomSalesLine."Virtual Item Process Status", 'S5.b: line status');
        _Assert.AreEqual(2, EcomSalesLine."Virtual Item Proc Retry Count", 'S5.b: retry count');
        _Assert.AreEqual(_SimulatedSaveFailureTok, EcomSalesLine."Virtual Item Process ErrMsg", 'S5.b: line error text');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Error, EcomSalesHeader."Coupon Processing Status", 'S5.b: document coupon status');
        _Assert.AreEqual(1, CountCouponsOfType(CouponType.Code), 'S5.b: coupons');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S5.b: coupon links');
        // [THEN] one "gave up" warning gives 2 attempts and the retry limit 2
        GaveUpText := SentrySubs.GetWarningText('retries_exhausted');
        _Assert.AreEqual(1, SentrySubs.Attempts('retries_exhausted'), 'S5.b: gave up warnings for the document');
        _Assert.AreEqual(2, WarningTagAsInteger(GaveUpText, 'e-com.retry_limit'), StrSubstNo(_WarningTagTok, 'S5.b', 'e-com.retry_limit', GaveUpText));
        _Assert.AreEqual(2, WarningTagAsInteger(GaveUpText, 'e-com.attempts'), StrSubstNo(_WarningTagTok, 'S5.b', 'e-com.attempts', GaveUpText));
        // [THEN] one status save warning for the document gives the save error, its error code and a recorded attempt
        SaveFailedText := SentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, SentrySubs.Attempts('status_save_failed'), 'S5.b: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.b', SaveFailedText, 'true');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenEveryLineChangeFails_WhenJobRunsTheLine_ThenNothingIsRecordedAndTheWarningSaysSo()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponSaveFailure: Codeunit "NPR EcomCouponSaveFailure";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        RunSucceeded: Boolean;
        SaveFailedText: Text;
    begin
        // [SCENARIO] When every change of the line fails, the job run ends with no error, the issued coupon stays, the line keeps the values it had before the run, and the status save warning says that no attempt was recorded.
        // [GIVEN] S5.c: a maximum retry count of 5, a captured coupon line of quantity 1 with one coupon type and no coupon link, and every change of the line fails
        SetMaxVirtualItemRetryCount(5);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        CouponSaveFailure.SetFailEveryModify(true);
        BindSubscription(CouponSaveFailure);

        // [WHEN] the coupon job runs the processor for the line
        SentryCapture.Start();
        SentrySubs.Start();
        RunSucceeded := RunProcessorAsJob(EcomSalesLine);
        UnbindSubscription(CouponSaveFailure);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, 1 coupon with 1 coupon link exists, and the line keeps an empty status, retry count 0 and no error text
        _Assert.AreEqual(true, RunSucceeded, 'S5.c: processor run without error');
        EcomSalesLine.Find();
        _Assert.AreEqual(1, CountCouponsOfType(CouponType.Code), 'S5.c: coupons');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S5.c: coupon links');
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::" ", EcomSalesLine."Virtual Item Process Status", 'S5.c: line status');
        _Assert.AreEqual(0, EcomSalesLine."Virtual Item Proc Retry Count", 'S5.c: retry count');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'S5.c: line error text');
        // [THEN] one status save warning is sent with no recorded attempt
        SaveFailedText := SentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, SentrySubs.Attempts('status_save_failed'), 'S5.c: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.c', SaveFailedText, 'false');
    end;

    [Test]
    [HandlerFunctions('ConfirmYesHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFails_WhenUserProcessesTheLine_ThenUserSeesTheSaveErrorAndTheAttemptIsRecorded()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponSaveFailure: Codeunit "NPR EcomCouponSaveFailure";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
    begin
        // [SCENARIO] When the status save fails while a user runs "Process Virtual Item", the user sees the save error, the coupon stays, and the attempt is recorded with the save error and no retry count.
        // [GIVEN] S5.d: a maximum retry count of 5, a captured coupon line of quantity 1 with one coupon type and no coupon link, and a status save that fails when it marks the line Processed
        SetMaxVirtualItemRetryCount(5);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        Commit();
        BindSubscription(CouponSaveFailure);

        // [WHEN] a user runs "Process Virtual Item" for the line
        SentryCapture.Start();
        SentrySubs.Start();
        asserterror EcomVirtualItemMgt.ProcessVirtualItemLineWithConfirmation(EcomSalesLine);
        UnbindSubscription(CouponSaveFailure);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the user sees the save error
        _Assert.ExpectedError(_SimulatedSaveFailureTok);
        // [THEN] 1 coupon with 1 coupon link exists, the line has an empty status, retry count 0 and the save error as error text, and one status save warning is sent
        EcomSalesLine.Find();
        _Assert.AreEqual(1, CountCouponsOfType(CouponType.Code), 'S5.d: coupons');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S5.d: coupon links');
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::" ", EcomSalesLine."Virtual Item Process Status", 'S5.d: line status');
        _Assert.AreEqual(0, EcomSalesLine."Virtual Item Proc Retry Count", 'S5.d: retry count');
        _Assert.AreEqual(_SimulatedSaveFailureTok, EcomSalesLine."Virtual Item Process ErrMsg", 'S5.d: line error text');
        _Assert.AreEqual(1, SentrySubs.Attempts('status_save_failed'), 'S5.d: status save warnings for the document');
        AssertStatusSaveWarningTags('S5.d', SentrySubs.GetWarningText('status_save_failed'), 'true');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStatusSaveFails_WhenJobRunsTheLine_ThenTheWarningPayloadIsSentAndTheScopeIsClosed()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponSaveFailure: Codeunit "NPR EcomCouponSaveFailure";
        Sentry: Codeunit "NPR Sentry";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        RunSucceeded: Boolean;
        ScopeOpenAfterRun: Boolean;
        SaveFailedPayloads: Integer;
    begin
        // [SCENARIO] When the status save fails on a job run, the run sends one Sentry payload with the status save warning and the save error, and closes the Sentry scope it opened.
        // [GIVEN] S5 guard: a maximum retry count of 5, a captured coupon line of quantity 1 with one coupon type and no coupon link on a new document, and a status save that fails when it marks the line Processed
        SetMaxVirtualItemRetryCount(5);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 1, 100);
        BindSubscription(CouponSaveFailure);

        // [WHEN] the coupon job runs the processor for the line
        SentryCapture.Start();
        RunSucceeded := RunProcessorAsJob(EcomSalesLine);
        SaveFailedPayloads := SentryCapture.Count('status_save_failed', _SimulatedSaveFailureTok);
        ScopeOpenAfterRun := Sentry.HasActiveTransaction();
        UnbindSubscription(CouponSaveFailure);
        Sentry.FinalizeScope();
        SentryCapture.Stop();

        // [THEN] the run ends with no error, the run closed its Sentry scope, and exactly one payload with the status save warning and the save error was sent by the run
        _Assert.AreEqual(true, RunSucceeded, 'S5 guard: processor run without error');
        _Assert.AreEqual(false, ScopeOpenAfterRun, 'S5 guard: Sentry scope still open after the run');
        _Assert.AreEqual(1, SaveFailedPayloads, 'S5 guard: payloads sent by the run with "status_save_failed" and "Simulated status save failure"');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTwoLinesWithoutCouponType_WhenJobRunsEachLine_ThenOneGaveUpWarningIsSent()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstLine: Record "NPR Ecom Sales Line";
        SecondLine: Record "NPR Ecom Sales Line";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        ItemNo: Code[20];
        FirstRunSucceeded: Boolean;
        SecondRunSucceeded: Boolean;
        GaveUpWarningsAfterFirstRun: Integer;
        GaveUpWarningsAfterSecondRun: Integer;
        GaveUpText: Text;
    begin
        // [SCENARIO] When two coupon lines of one document fail their issue step at the maximum retry count, both lines and the document go to Error and one "gave up" warning is sent for the document with the retry limit of the setup.
        // [GIVEN] S6.a: a maximum retry count of 1, and a document with coupon status Pending and two captured coupon lines of quantity 1 on an item with no coupon type and no coupon link
        SetMaxVirtualItemRetryCount(1);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        ItemNo := _LibInventory.CreateItemNo();
        CreateCapturedCouponLine(FirstLine, EcomSalesHeader, ItemNo, 1, 100);
        CreateCapturedCouponLine(SecondLine, EcomSalesHeader, ItemNo, 1, 100);

        // [WHEN] the coupon job runs the processor once for each line
        SentryCapture.Start();
        SentrySubs.Start();
        FirstRunSucceeded := RunProcessorAsJob(FirstLine);
        GaveUpWarningsAfterFirstRun := SentrySubs.Attempts('retries_exhausted');
        GaveUpText := SentrySubs.GetWarningText('retries_exhausted');
        SecondRunSucceeded := RunProcessorAsJob(SecondLine);
        GaveUpWarningsAfterSecondRun := SentrySubs.Attempts('retries_exhausted');
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] both runs end with no error, each line is Error with retry count 1 and the setup error as error text, and the document coupon status is Error
        _Assert.AreEqual(true, FirstRunSucceeded, 'S6.a: processor run of the first line without error');
        _Assert.AreEqual(true, SecondRunSucceeded, 'S6.a: processor run of the second line without error');
        FirstLine.Find();
        SecondLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(FirstLine."Virtual Item Process Status"::Error, FirstLine."Virtual Item Process Status", 'S6.a: status of the first line');
        _Assert.AreEqual(1, FirstLine."Virtual Item Proc Retry Count", 'S6.a: retry count of the first line');
        _Assert.AreEqual(StrSubstNo(_NoCouponTypeErr, FirstLine.RecordId()), FirstLine."Virtual Item Process ErrMsg", 'S6.a: error text of the first line');
        _Assert.AreEqual(SecondLine."Virtual Item Process Status"::Error, SecondLine."Virtual Item Process Status", 'S6.a: status of the second line');
        _Assert.AreEqual(1, SecondLine."Virtual Item Proc Retry Count", 'S6.a: retry count of the second line');
        _Assert.AreEqual(StrSubstNo(_NoCouponTypeErr, SecondLine.RecordId()), SecondLine."Virtual Item Process ErrMsg", 'S6.a: error text of the second line');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Error, EcomSalesHeader."Coupon Processing Status", 'S6.a: document coupon status');
        // [THEN] the run of the first line sends one "gave up" warning for the document with 1 attempt and the retry limit 1, and the run of the second line sends none
        _Assert.AreEqual(1, GaveUpWarningsAfterFirstRun, 'S6.a: gave up warnings after the run of the first line');
        _Assert.AreEqual(1, GaveUpWarningsAfterSecondRun, 'S6.a: gave up warnings after the run of the second line');
        _Assert.AreEqual(1, WarningTagAsInteger(GaveUpText, 'e-com.retry_limit'), StrSubstNo(_WarningTagTok, 'S6.a', 'e-com.retry_limit', GaveUpText));
        _Assert.AreEqual(1, WarningTagAsInteger(GaveUpText, 'e-com.attempts'), StrSubstNo(_WarningTagTok, 'S6.a', 'e-com.attempts', GaveUpText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTwoCapturedLines_WhenCouponJobRunsTheDocument_ThenEachLineIsProcessedOnce()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstLine: Record "NPR Ecom Sales Line";
        SecondLine: Record "NPR Ecom Sales Line";
        EcomAppSetWatch: Codeunit "NPR Ecom App Set Watch";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        ItemNo: Code[20];
    begin
        // [SCENARIO] The coupon job loop processes each captured coupon line of a document once and completes the document.
        // [GIVEN] a captured document with two captured coupon lines of quantity 1 on an item with a coupon type
        EcomAppSetWatch.ResetForTest();
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Coupons Exist" := true;
        EcomSalesHeader."Capture Processing Status" := EcomSalesHeader."Capture Processing Status"::Processed;
        EcomSalesHeader.Modify();
        ItemNo := _LibEcom.CreateEcomCouponItem(CouponType);
        CreateCapturedCouponLine(FirstLine, EcomSalesHeader, ItemNo, 1, 100);
        CreateCapturedCouponLine(SecondLine, EcomSalesHeader, ItemNo, 1, 100);
        Commit();

        // [WHEN] the coupon job runs the document
        SentryCapture.Start();
        EcomVirtualItemMgt.CreateCoupons(EcomSalesHeader, false, true);
        SentryCapture.Stop();

        // [THEN] each line is Processed with retry count 1 and one coupon link, and the document coupon status is Processed
        FirstLine.Find();
        SecondLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(FirstLine."Virtual Item Process Status"::Processed, FirstLine."Virtual Item Process Status", 'Status of the first line');
        _Assert.AreEqual(1, FirstLine."Virtual Item Proc Retry Count", 'Retry count of the first line');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, FirstLine), 'Coupon links of the first line');
        _Assert.AreEqual(SecondLine."Virtual Item Process Status"::Processed, SecondLine."Virtual Item Process Status", 'Status of the second line');
        _Assert.AreEqual(1, SecondLine."Virtual Item Proc Retry Count", 'Retry count of the second line');
        _Assert.AreEqual(1, CountCouponLinks(EcomSalesHeader, SecondLine), 'Coupon links of the second line');
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", 'Document coupon status');
    end;

    [Test]
    [HandlerFunctions('ConfirmYesHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineWithoutCouponType_WhenUserProcessesTheLine_ThenUserSeesTheIssueError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        IssueErrorText: Text;
    begin
        // [SCENARIO] When a user runs "Process Virtual Item" for a coupon line whose item has no coupon type, the user sees the issue error, and the line stores it with no retry count.
        // [GIVEN] S7.a: a maximum retry count of 3, and a captured coupon line of quantity 1 on an item with no coupon type and no coupon link
        SetMaxVirtualItemRetryCount(3);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibInventory.CreateItemNo(), 1, 100);
        IssueErrorText := StrSubstNo(_NoCouponTypeErr, EcomSalesLine.RecordId());
        Commit();

        // [WHEN] a user runs "Process Virtual Item" for the line
        SentryCapture.Start();
        SentrySubs.Start();
        asserterror EcomVirtualItemMgt.ProcessVirtualItemLineWithConfirmation(EcomSalesLine);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the user sees the issue error
        _Assert.ExpectedError(IssueErrorText);
        // [THEN] the line has an empty status, retry count 0 and the issue error as error text, no coupon link exists, and no "coupon run failed" warning is sent
        EcomSalesLine.Find();
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::" ", EcomSalesLine."Virtual Item Process Status", 'S7.a: line status');
        _Assert.AreEqual(0, EcomSalesLine."Virtual Item Proc Retry Count", 'S7.a: retry count');
        _Assert.AreEqual(IssueErrorText, EcomSalesLine."Virtual Item Process ErrMsg", 'S7.a: line error text');
        _Assert.AreEqual(0, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S7.a: coupon links');
        _Assert.AreEqual(0, SentrySubs.Attempts('run_failed'), 'S7.a: coupon run failed warnings');
    end;

    [Test]
    [HandlerFunctions('ConfirmYesHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenLineWithoutCouponTypeAndEveryLineChangeFails_WhenUserProcessesTheLine_ThenUserSeesTheSaveError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        CouponSaveFailure: Codeunit "NPR EcomCouponSaveFailure";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        UserErrorText: Text;
        SaveFailedText: Text;
        NoCouponTypeTok: Label 'Unable to identify the coupon type', Locked = true;
        RecordedAttemptFailureTok: Label 'Simulated recorded attempt failure', Locked = true;
    begin
        // [SCENARIO] When a user runs "Process Virtual Item" for a coupon line whose item has no coupon type and every change of the line fails, the user sees the save error and not the issue error, and the line keeps the values it had before the run.
        // [GIVEN] S7.b: a maximum retry count of 3, a captured coupon line of quantity 1 on an item with no coupon type and no coupon link, and every change of the line fails
        SetMaxVirtualItemRetryCount(3);
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibInventory.CreateItemNo(), 1, 100);
        Commit();
        CouponSaveFailure.SetFailEveryModify(true);
        BindSubscription(CouponSaveFailure);

        // [WHEN] a user runs "Process Virtual Item" for the line
        SentryCapture.Start();
        SentrySubs.Start();
        asserterror EcomVirtualItemMgt.ProcessVirtualItemLineWithConfirmation(EcomSalesLine);
        UnbindSubscription(CouponSaveFailure);
        SentrySubs.Stop();
        SentryCapture.Stop();

        // [THEN] the user sees the save error, and neither the issue error nor the error of the recorded attempt
        UserErrorText := GetLastErrorText();
        _Assert.ExpectedError(_SimulatedSaveFailureTok);
        _Assert.IsFalse(UserErrorText.Contains(NoCouponTypeTok), StrSubstNo(_NotContainsTok, 'S7.b: error the user sees', NoCouponTypeTok, UserErrorText));
        _Assert.IsFalse(UserErrorText.Contains(RecordedAttemptFailureTok), StrSubstNo(_NotContainsTok, 'S7.b: error the user sees', RecordedAttemptFailureTok, UserErrorText));
        // [THEN] the line keeps an empty status, retry count 0 and no error text, no coupon link exists, one status save warning says that no attempt was recorded, and no "coupon run failed" warning is sent
        EcomSalesLine.Find();
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::" ", EcomSalesLine."Virtual Item Process Status", 'S7.b: line status');
        _Assert.AreEqual(0, EcomSalesLine."Virtual Item Proc Retry Count", 'S7.b: retry count');
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", 'S7.b: line error text');
        _Assert.AreEqual(0, CountCouponLinks(EcomSalesHeader, EcomSalesLine), 'S7.b: coupon links');
        SaveFailedText := SentrySubs.GetWarningText('status_save_failed');
        _Assert.AreEqual(1, SentrySubs.Attempts('status_save_failed'), 'S7.b: status save warnings for the document');
        AssertStatusSaveWarningTags('S7.b', SaveFailedText, 'false');
        _Assert.AreEqual(0, SentrySubs.Attempts('run_failed'), 'S7.b: coupon run failed warnings');
    end;

    [ConfirmHandler]
    procedure ConfirmYesHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        _Assert.AreEqual(_ProcessVirtualItemQst, Question, 'Confirm question of "Process Virtual Item"');
        Reply := true;
    end;
    #endregion

    #region Helpers

    local procedure AssertOneIssuedCoupon(DocumentText: Text; Context: Text)
    var
        NpDcCoupon: Record "NPR NpDc Coupon";
        NpDcArchCoupon: Record "NPR NpDc Arch. Coupon";
        RootObject: JsonObject;
        LineObject: JsonObject;
        AssetObject: JsonObject;
        LinesArray: JsonArray;
        AssetsArray: JsonArray;
        JToken: JsonToken;
        LineToken: JsonToken;
        AssetToken: JsonToken;
        AssetId: Guid;
        AssetCount: Integer;
        ReferenceNo: Text;
    begin
        RootObject.ReadFrom(DocumentText);
        RootObject.Get('salesDocumentLines', JToken);
        LinesArray := JToken.AsArray();
        _Assert.AreEqual(1, LinesArray.Count(), 'Expected exactly one sales document line. ' + Context);

        LinesArray.Get(0, LineToken);
        LineObject := LineToken.AsObject();
        LineObject.Get('issuedAssets', JToken);
        AssetsArray := JToken.AsArray();
        _Assert.AreEqual(1, AssetsArray.Count(), 'Expected exactly one issued asset for the qty=1 coupon line. ' + Context);

        foreach AssetToken in AssetsArray do begin
            AssetObject := AssetToken.AsObject();

            AssetObject.Get('type', JToken);
            _Assert.AreEqual('coupon', JToken.AsValue().AsText(), 'Issued asset type should be coupon. ' + Context);

            AssetObject.Get('id', JToken);
            _Assert.IsTrue(Evaluate(AssetId, JToken.AsValue().AsText()), 'issuedAssets id must be a valid Guid. ' + Context);

            if NpDcCoupon.GetBySystemId(AssetId) then
                ReferenceNo := NpDcCoupon."Reference No."
            else begin
                _Assert.IsTrue(NpDcArchCoupon.GetBySystemId(AssetId), 'GetBySystemId must resolve the emitted issuedAssets id to a coupon or an archived coupon. ' + Context);
                ReferenceNo := NpDcArchCoupon."Reference No.";
            end;
            AssetObject.Get('referenceNo', JToken);
            _Assert.AreEqual(ReferenceNo, JToken.AsValue().AsText(), 'issuedAssets referenceNo must match the resolved coupon. ' + Context);

            AssetCount += 1;
        end;
        _Assert.AreEqual(1, AssetCount, 'Exactly one issued asset should have been asserted. ' + Context);
    end;

    local procedure CreateCapturedCouponLine(var EcomSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header"; ItemNo: Code[20]; Qty: Decimal; UnitPrice: Decimal)
    begin
        EcomSalesLine.Init();
        EcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesLine."Line No." := GetNextLineNo(EcomSalesHeader);
        EcomSalesLine.Type := EcomSalesLine.Type::Item;
        EcomSalesLine.Subtype := EcomSalesLine.Subtype::Coupon;
        EcomSalesLine."No." := ItemNo;
        EcomSalesLine.Quantity := Qty;
        EcomSalesLine."Unit Price" := UnitPrice;
        EcomSalesLine."Line Amount" := Qty * UnitPrice;
        EcomSalesLine.Captured := true;
        EcomSalesLine.Insert(true);
    end;

    local procedure CreateProcessedCouponDocument(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var EcomSalesLine: Record "NPR Ecom Sales Line"; var CouponType: Record "NPR NpDc Coupon Type"; Qty: Decimal)
    var
        CouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."External No." := _LibEcom.NextExternalNo('CPNARCH');
        EcomSalesHeader.Modify();
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), Qty, 100);
        CouponImpl.Process(EcomSalesLine);
    end;

    local procedure ArchiveDocumentCoupons(EcomSalesHeader: Record "NPR Ecom Sales Header"; var CouponSystemIds: List of [Guid]; var ReferenceNos: List of [Text])
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
        NpDcCoupon: Record "NPR NpDc Coupon";
        NpDcCouponMgt: Codeunit "NPR NpDc Coupon Mgt.";
    begin
        EcomSalesCouponLink.SetRange(Source, EcomSalesCouponLink.Source::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesCouponLink.FindSet();
        repeat
            NpDcCoupon.GetBySystemId(EcomSalesCouponLink."Coupon System Id");
            CouponSystemIds.Add(NpDcCoupon.SystemId);
            ReferenceNos.Add(NpDcCoupon."Reference No.");
            NpDcCouponMgt.ArchiveCoupon(NpDcCoupon);
        until EcomSalesCouponLink.Next() = 0;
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

    local procedure RunProcessorAsJob(var EcomSalesLine: Record "NPR Ecom Sales Line"): Boolean
    begin
        exit(RunProcessor(EcomSalesLine, false, true));
    end;

    local procedure RunProcessorAsUserAction(var EcomSalesLine: Record "NPR Ecom Sales Line"): Boolean
    begin
        exit(RunProcessor(EcomSalesLine, true, false));
    end;

    local procedure RunProcessor(var EcomSalesLine: Record "NPR Ecom Sales Line"; ShowError: Boolean; UpdateRetryCount: Boolean): Boolean
    var
        CouponProcess: Codeunit "NPR EcomCreateCouponProcess";
    begin
        // Production callers start the processor with no open write transaction, which Codeunit.Run with a used return value requires.
        Commit();
        CouponProcess.SetShowError(ShowError);
        CouponProcess.SetUpdateRetryCount(UpdateRetryCount);
        exit(CouponProcess.Run(EcomSalesLine));
    end;

    local procedure CreateLineWithStoredCouponLinks(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var EcomSalesLine: Record "NPR Ecom Sales Line"; var CouponType: Record "NPR NpDc Coupon Type"; LinkCount: Integer)
    begin
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        CreateCapturedCouponLine(EcomSalesLine, EcomSalesHeader, _LibEcom.CreateEcomCouponItem(CouponType), 2, 100);
        InsertCouponLinks(EcomSalesHeader, EcomSalesLine, LinkCount);
    end;

    local procedure InsertCouponLink(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
    begin
        EcomSalesCouponLink.Init();
        EcomSalesCouponLink."Source" := EcomSalesCouponLink."Source"::"Ecom Sales Document";
        EcomSalesCouponLink."Source System Id" := EcomSalesHeader.SystemId;
        EcomSalesCouponLink."Source Line System Id" := EcomSalesLine.SystemId;
        EcomSalesCouponLink."Coupon System Id" := CreateGuid();
        EcomSalesCouponLink."Entry No." := 0;
        EcomSalesCouponLink.Insert(true);
    end;

    local procedure CountCouponLinks(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"): Integer
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
    begin
        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink."Source"::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesCouponLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        exit(EcomSalesCouponLink.Count());
    end;

    local procedure CountLinkedCouponsOfType(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; CouponTypeCode: Code[20]): Integer
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
        NpDcCoupon: Record "NPR NpDc Coupon";
        LinkedCoupons: List of [Guid];
    begin
        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink."Source"::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesCouponLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        if EcomSalesCouponLink.FindSet() then
            repeat
                if NpDcCoupon.GetBySystemId(EcomSalesCouponLink."Coupon System Id") then
                    if (NpDcCoupon."Coupon Type" = CouponTypeCode) and not LinkedCoupons.Contains(NpDcCoupon.SystemId) then
                        LinkedCoupons.Add(NpDcCoupon.SystemId);
            until EcomSalesCouponLink.Next() = 0;
        exit(LinkedCoupons.Count());
    end;

    local procedure AssertStoredLinksRow(Row: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var EcomSalesLine: Record "NPR Ecom Sales Line"; CouponType: Record "NPR NpDc Coupon Type"; LinkCount: Integer)
    var
        LineValueTok: Label '%1: %2 of line %3', Locked = true;
    begin
        EcomSalesLine.Find();
        EcomSalesHeader.Find();
        _Assert.AreEqual(0, CountCouponsOfType(CouponType.Code), Row + ': coupons');
        _Assert.AreEqual(LinkCount, CountCouponLinks(EcomSalesHeader, EcomSalesLine), StrSubstNo(LineValueTok, Row, 'coupon links', EcomSalesLine."Line No."));
        _Assert.AreEqual(EcomSalesLine."Virtual Item Process Status"::Processed, EcomSalesLine."Virtual Item Process Status", StrSubstNo(LineValueTok, Row, 'status', EcomSalesLine."Line No."));
        _Assert.AreEqual('', EcomSalesLine."Virtual Item Process ErrMsg", StrSubstNo(LineValueTok, Row, 'error text', EcomSalesLine."Line No."));
        _Assert.AreEqual(1, EcomSalesLine."Virtual Item Proc Retry Count", StrSubstNo(LineValueTok, Row, 'retry count', EcomSalesLine."Line No."));
        _Assert.AreEqual(EcomSalesHeader."Coupon Processing Status"::Processed, EcomSalesHeader."Coupon Processing Status", Row + ': document coupon status');
    end;

    local procedure InsertCouponLinks(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; LinkCount: Integer)
    var
        i: Integer;
    begin
        for i := 1 to LinkCount do
            InsertCouponLink(EcomSalesHeader, EcomSalesLine);
    end;

    local procedure SetMaxVirtualItemRetryCount(MaxRetryCount: Integer)
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
    begin
        _LibEcom.GetIncEcomSalesDocSetup(IncEcomSalesDocSetup);
        IncEcomSalesDocSetup."Max Virtual Item Retry Count" := MaxRetryCount;
        IncEcomSalesDocSetup.Modify();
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

    local procedure CountCouponsOfType(CouponTypeCode: Code[20]): Integer
    var
        NpDcCoupon: Record "NPR NpDc Coupon";
    begin
        NpDcCoupon.SetRange("Coupon Type", CouponTypeCode);
        exit(NpDcCoupon.Count());
    end;
    #endregion
}
#endif