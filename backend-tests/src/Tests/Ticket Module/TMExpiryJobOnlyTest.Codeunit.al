// [FEATURE] [Ticketing] [Reservation Expiry]
codeunit 85670 "NPR TM ExpiryJobOnlyTest"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _IsInitialized: Boolean;
        ReservationPathTok: Label '/ticket/reservation', Locked = true;
        ExternalOrderNoTok: Label 'EXPIRYJOB-T2', Locked = true;
        CallSucceedsLbl: Label '%1: %2 succeeds: %3', Locked = true;
        SetupFailedLbl: Label 'Setup: %1 must succeed: %2', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStaleToken_WhenPosTicketSaleLineIsInserted_ThenStaleTokenStaysRegistered()
    var
        Item: Record Item;
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SaleLinePOS: Record "NPR POS Sale Line";
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSession: Codeunit "NPR POS Session";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        StaleToken: Text[100];
        OwnReservationLbl: Label 'S1.a: the sale line %1 of receipt %2 has its own reservation', Locked = true;
        OwnStatusLbl: Label 'S1.a: request status of the sale line''s own reservation row %1 is REGISTERED', Locked = true;
    begin
        // [SCENARIO] Inserting a POS ticket sale line leaves another sale's past-due reservation REGISTERED with its tickets, and gives the new line its own REGISTERED reservation.
        Initialize();

        // [GIVEN] S1.a: the old switch off, an open POS sale, then a stale token T1 for 2 tickets of the fixture item on no receipt
        SetOldSwitchOff();
        Item.Get(CreateFixtureItem());
        CreatePosMasterData(POSStore, POSUnit);
        UpdateItemForPOSSaleUsage(Item, POSUnit, POSStore);
        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, POSUnit, POSSale);
        StaleToken := CreateStaleToken(Item."No.");

        // [WHEN] A POS sale line for 1 ticket of the fixture item is inserted
        LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 1);

        // [THEN] T1 is untouched
        AssertStaleTokenUntouched(StaleToken, 'S1.a');

        // [THEN] The sale line has its own REGISTERED reservation
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        TicketReservationRequest.SetFilter("Receipt No.", '=%1', SaleLinePOS."Sales Ticket No.");
        TicketReservationRequest.SetFilter("Line No.", '=%1', SaleLinePOS."Line No.");
        _Assert.IsTrue(TicketReservationRequest.FindSet(), StrSubstNo(OwnReservationLbl, SaleLinePOS."Line No.", SaleLinePOS."Sales Ticket No."));
        repeat
            _Assert.AreEqual(TicketReservationRequest."Request Status"::REGISTERED, TicketReservationRequest."Request Status", StrSubstNo(OwnStatusLbl, TicketReservationRequest."Entry No."));
        until (TicketReservationRequest.Next() = 0);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStaleToken_WhenSoapMakeReservation_ThenStaleTokenStaysRegistered()
    var
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ItemNo: Code[20];
        StaleToken: Text[100];
        NewToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // [SCENARIO] A SOAP ticket reservation leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.a: the old switch off and a stale token T1 for 2 tickets of the fixture item
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] SOAP MakeTicketReservation reserves 1 ticket of the fixture item
        ApiOk := TicketApiLibrary.MakeReservation(1, ItemNo, 1, '', '', NewToken, ResponseMessage);

        // [THEN] The reservation succeeds and T1 is untouched
        _Assert.IsTrue(ApiOk, StrSubstNo(CallSucceedsLbl, 'S2.a', 'SOAP MakeTicketReservation', ResponseMessage));
        AssertStaleTokenUntouched(StaleToken, 'S2.a');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStaleToken_WhenSoapReserveConfirmAndArrive_ThenStaleTokenStaysRegistered()
    var
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ItemNo: Code[20];
        MemberNumber: Code[20];
        StaleToken: Text[100];
        NewToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // [SCENARIO] A SOAP reserve, confirm and arrive call for a member's guest ticket leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.b: the old switch off, a member whose membership admits the fixture item as a guest ticket (the operation requires a member number), then a stale token T1 for 2 tickets of the fixture item
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        MemberNumber := CreateMemberWithGuestTicketsOf(ItemNo);
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] SOAP MakeTicketReservationConfirmAndValidateArrival reserves, confirms and admits 1 ticket of the fixture item for the member under a new document id
        ApiOk := TicketApiLibrary.MakeReservationConfirmAndValidateArrival(1, ItemNo, 1, MemberNumber, '', NewToken, ResponseMessage);

        // [THEN] The call succeeds and T1 is untouched
        _Assert.IsTrue(ApiOk, StrSubstNo(CallSucceedsLbl, 'S2.b', 'SOAP MakeTicketReservationConfirmAndValidateArrival', ResponseMessage));
        AssertStaleTokenUntouched(StaleToken, 'S2.b');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenConfirmedTicketAndStaleToken_WhenSoapGetTicketChangeRequest_ThenStaleTokenStaysRegistered()
    var
        TempTicket: Record "NPR TM Ticket" temporary;
        TempChangeRequest: Record "NPR TM Ticket Reservation Req." temporary;
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ItemNo: Code[20];
        StaleToken: Text[100];
        ChangeToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // [SCENARIO] A SOAP ticket change request leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.c: the old switch off, T2 reserved and confirmed for 1 ticket of the fixture item, then a stale token T1 for 2 tickets
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        ReserveAndConfirmOneTicket(ItemNo, TempTicket);
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] SOAP GetTicketChangeRequest asks for a change of T2's ticket
        ApiOk := TicketApiLibrary.GetTicketChangeRequest(CopyStr(TempTicket."External Ticket No.", 1, 20), GetPinCode(TempTicket), ChangeToken, TempChangeRequest, ResponseMessage);

        // [THEN] The change request succeeds and T1 is untouched
        _Assert.IsTrue(ApiOk, StrSubstNo(CallSucceedsLbl, 'S2.c', 'SOAP GetTicketChangeRequest', ResponseMessage));
        AssertStaleTokenUntouched(StaleToken, 'S2.c');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenChangeRequestAndStaleToken_WhenSoapConfirmTicketChangeRequest_ThenStaleTokenStaysRegistered()
    var
        TempTicket: Record "NPR TM Ticket" temporary;
        TempCurrentRequest: Record "NPR TM Ticket Reservation Req." temporary;
        TempTargetRequest: Record "NPR TM Ticket Reservation Req." temporary;
        TempReservationResponse: Record "NPR TM Ticket Reserv. Resp." temporary;
        AdmissionScheduleEntry: Record "NPR TM Admis. Schedule Entry";
        TicketBom: Record "NPR TM Ticket Admission BOM";
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ItemNo: Code[20];
        StaleToken: Text[100];
        ChangeToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // [SCENARIO] Confirming a SOAP ticket change request leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.d: the old switch off, T2 confirmed for 1 ticket, a change request for T2's ticket to another schedule entry of the fixture, then a stale token T1 for 2 tickets
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        TicketBom.SetFilter("Item No.", '=%1', ItemNo);
        TicketBom.FindFirst();
        TicketBom."Reschedule Policy" := TicketBom."Reschedule Policy"::UNTIL_USED;
        TicketBom.Modify();
        ReserveAndConfirmOneTicket(ItemNo, TempTicket);
        _Assert.IsTrue(
            TicketApiLibrary.GetTicketChangeRequest(CopyStr(TempTicket."External Ticket No.", 1, 20), GetPinCode(TempTicket), ChangeToken, TempCurrentRequest, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the change request for T2''s ticket', ResponseMessage));
        TempCurrentRequest.FindFirst();
        TempTargetRequest.TransferFields(TempCurrentRequest, true);
        AdmissionScheduleEntry.SetFilter("Admission Code", '=%1', TempTargetRequest."Admission Code");
        AdmissionScheduleEntry.SetFilter(Cancelled, '=%1', false);
        AdmissionScheduleEntry.SetFilter("External Schedule Entry No.", '>%1', TempTargetRequest."External Adm. Sch. Entry No.");
        _Assert.IsTrue(AdmissionScheduleEntry.FindFirst(), 'Setup: the fixture must have another schedule entry for the change.');
        TempTargetRequest."External Adm. Sch. Entry No." := AdmissionScheduleEntry."External Schedule Entry No.";
        TempTargetRequest.Insert();
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] SOAP ConfirmTicketChangeRequest confirms the change request
        ApiOk := TicketApiLibrary.ConfirmChangeTicketReservation(ChangeToken, TempCurrentRequest, TempTargetRequest, TempReservationResponse, ResponseMessage);

        // [THEN] The confirmation succeeds and T1 is untouched
        _Assert.IsTrue(ApiOk, StrSubstNo(CallSucceedsLbl, 'S2.d', 'SOAP ConfirmTicketChangeRequest', ResponseMessage));
        AssertStaleTokenUntouched(StaleToken, 'S2.d');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenConfirmedTicketAndStaleToken_WhenSoapRevokeTicketReservation_ThenStaleTokenStaysRegistered()
    var
        TempTicket: Record "NPR TM Ticket" temporary;
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ItemNo: Code[20];
        StaleToken: Text[100];
        RevokeToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // [SCENARIO] A SOAP ticket revoke request leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.e: the old switch off, T2 reserved and confirmed for 1 ticket of the fixture item, then a stale token T1 for 2 tickets
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        ReserveAndConfirmOneTicket(ItemNo, TempTicket);
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] SOAP RevokeTicketReservation asks to revoke T2's ticket
        ApiOk := TicketApiLibrary.RevokeTicketReservation(TempTicket."External Ticket No.", GetPinCode(TempTicket), RevokeToken, ResponseMessage);

        // [THEN] The revoke request succeeds and T1 is untouched
        _Assert.IsTrue(ApiOk, StrSubstNo(CallSucceedsLbl, 'S2.e', 'SOAP RevokeTicketReservation', ResponseMessage));
        AssertStaleTokenUntouched(StaleToken, 'S2.e');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenRevokeRequestAndStaleToken_WhenSoapConfirmRevokeRequest_ThenStaleTokenStaysRegistered()
    var
        TempTicket: Record "NPR TM Ticket" temporary;
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ItemNo: Code[20];
        StaleToken: Text[100];
        RevokeToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // [SCENARIO] Confirming a SOAP revoke request leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.f: the old switch off, T2 confirmed for 1 ticket, a revoke request for T2's ticket, then a stale token T1 for 2 tickets
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        ReserveAndConfirmOneTicket(ItemNo, TempTicket);
        _Assert.IsTrue(
            TicketApiLibrary.RevokeTicketReservation(TempTicket."External Ticket No.", GetPinCode(TempTicket), RevokeToken, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the revoke request for T2''s ticket', ResponseMessage));
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] SOAP ConfirmRevokeRequest confirms the revoke request
        ApiOk := TicketApiLibrary.ConfirmRevokeRequest(RevokeToken, '', ResponseMessage);

        // [THEN] The confirmation succeeds and T1 is untouched
        _Assert.IsTrue(ApiOk, StrSubstNo(CallSucceedsLbl, 'S2.f', 'SOAP ConfirmRevokeRequest', ResponseMessage));
        AssertStaleTokenUntouched(StaleToken, 'S2.f');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStaleToken_WhenRestPostTicketReservation_ThenStaleTokenStaysRegistered()
    var
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        ItemNo: Code[20];
        StaleToken: Text[100];
        Response: JsonObject;
        BodyText: Text;
    begin
        // [SCENARIO] A REST ticket reservation leaves another past-due reservation REGISTERED with its tickets.
        Initialize();

        // [GIVEN] S2.g: the old switch off and a stale token T1 for 2 tickets of the fixture item
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] REST POST /ticket/reservation reserves 1 ticket of the fixture item
        SentryCapture.Start();
        Response := PostReservationOfOneTicket(ItemNo);
        SentryCapture.Stop();

        // [THEN] The reservation succeeds and T1 is untouched
        LibraryAPI.GetResponseBody(Response).WriteTo(BodyText);
        _Assert.IsTrue(LibraryAPI.IsSuccessStatusCode(Response), StrSubstNo(CallSucceedsLbl, 'S2.g', 'REST POST /ticket/reservation', BodyText));
        AssertStaleTokenUntouched(StaleToken, 'S2.g');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenStaleTokenAndOldSwitchOff_WhenJobExpiryPassRuns_ThenStaleTokenIsExpired()
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        TicketRequestManager: Codeunit "NPR TM Ticket Request Manager";
        ItemNo: Code[20];
        StaleToken: Text[100];
        HandledTokens: Integer;
        ExpiredStatusLbl: Label 'S3.a: request status of T1 row %1 is EXPIRED', Locked = true;
    begin
        // [SCENARIO] The expiry job's pass expires a past-due reservation and deletes its tickets while the old switch is off.
        Initialize();

        // [GIVEN] S3.a: the old switch off, every other past-due token moved out of the pass's reach, then a stale token T1 for 2 tickets of the fixture item
        SetOldSwitchOff();
        ItemNo := CreateFixtureItem();
        StaleToken := CreateStaleToken(ItemNo);

        // [WHEN] One expiry pass of the job runs
        HandledTokens := TicketRequestManager.ExpireReservationRequestsV2_JobQueue();

        // [THEN] The pass reports 1 handled token, every row of T1 is EXPIRED and T1 has no tickets
        _Assert.AreEqual(1, HandledTokens, 'S3.a: tokens the expiry pass handled');
        TicketReservationRequest.SetFilter("Session Token ID", '=%1', StaleToken);
        _Assert.IsTrue(TicketReservationRequest.FindSet(), 'S3.a: T1 keeps its request rows, retained as EXPIRED');
        repeat
            _Assert.AreEqual(TicketReservationRequest."Request Status"::EXPIRED, TicketReservationRequest."Request Status", StrSubstNo(ExpiredStatusLbl, TicketReservationRequest."Entry No."));
        until (TicketReservationRequest.Next() = 0);
        _Assert.AreEqual(0, CountTicketsOfToken(StaleToken), 'S3.a: tickets of T1');
    end;

    local procedure Initialize()
    var
        LibraryTicketModule: Codeunit "NPR Library - Ticket Module";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
    begin
        if (_IsInitialized) then
            exit;

        LibraryTicketModule.CreateMinimalSetup();
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR API Ticketing');
        _IsInitialized := true;
    end;

    // Plain Modify of the switch: its OnValidate asks a Confirm when the switch turns on.
    local procedure SetOldSwitchOff()
    var
        TicketSetup: Record "NPR TM Ticket Setup";
    begin
        if (not TicketSetup.Get()) then begin
            TicketSetup.Init();
            TicketSetup.Insert();
        end;
        TicketSetup.ExpireReservationWithJobQueue := false;
        TicketSetup.Modify();
    end;

    local procedure CreateFixtureItem(): Code[20]
    var
        LibraryTicketModule: Codeunit "NPR Library - Ticket Module";
    begin
        exit(LibraryTicketModule.CreateScenario_SmokeTest());
    end;

    // A SOAP reservation for 2 tickets on no receipt, every row past its expiry by 60 seconds; other past-due tokens are parked first.
    local procedure CreateStaleToken(ItemNo: Code[20]) Token: Text[100]
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        ResponseMessage: Text;
    begin
        ParkOtherPastDueTokens();
        _Assert.IsTrue(
            TicketApiLibrary.MakeReservation(1, ItemNo, 2, '', '', Token, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the reservation of the stale token T1', ResponseMessage));
        _Assert.AreEqual(2, CountTicketsOfToken(Token), 'Setup: the stale token T1 holds 2 tickets');

        TicketReservationRequest.SetFilter("Session Token ID", '=%1', Token);
        TicketReservationRequest.ModifyAll("Expires Date Time", CurrentDateTime() - 60 * 1000);
    end;

    // A member of an active membership whose setup admits every admission of the item as an unlimited guest ticket.
    local procedure CreateMemberWithGuestTicketsOf(ItemNo: Code[20]): Code[20]
    var
        MemberItem: Record Item;
        Membership: Record "NPR MM Membership";
        Member: Record "NPR MM Member";
        MemberInfoCapture: Record "NPR MM Member Info Capture";
        MembersAdmisSetup: Record "NPR MM Members. Admis. Setup";
        TicketBom: Record "NPR TM Ticket Admission BOM";
        LibraryInventory: Codeunit "NPR Library - Inventory";
        MemberLibrary: Codeunit "NPR Library - Member Module";
        MemberApiLibrary: Codeunit "NPR Library - Member XML API";
        MembershipCode: Code[20];
        MembershipEntryNo: Integer;
        MemberEntryNo: Integer;
        ResponseMessage: Text;
    begin
        MemberLibrary.Initialize();
        MembershipCode := MemberLibrary.GenerateCode20();
        MemberLibrary.SetupMembership_Simple(MemberLibrary.SetupCommunity_Simple(), MembershipCode, '', 'Guest ticket membership');
        LibraryInventory.CreateItem(MemberItem);
        MemberLibrary.SetupSimpleMembershipSalesItem(MemberItem."No.", MembershipCode);

        _Assert.IsTrue(
            MemberApiLibrary.CreateMembership(MemberItem."No.", MembershipEntryNo, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the membership of the guest ticket member', ResponseMessage));
        Membership.Get(MembershipEntryNo);
        MemberLibrary.SetRandomMemberInfoData(MemberInfoCapture);
        _Assert.IsTrue(
            MemberApiLibrary.AddMembershipMember(Membership, MemberInfoCapture, MemberEntryNo, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the guest ticket member', ResponseMessage));
        Member.Get(MemberEntryNo);

        TicketBom.SetFilter("Item No.", '=%1', ItemNo);
        TicketBom.FindSet();
        repeat
            MemberLibrary.CreateMembershipGuestAdmissionSetup(MembershipCode, TicketBom."Admission Code", MembersAdmisSetup."Ticket No. Type"::ITEM, ItemNo, -1, 'Guest ticket');
        until (TicketBom.Next() = 0);

        exit(Member."External Member No.");
    end;

    local procedure ParkOtherPastDueTokens()
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
    begin
        TicketReservationRequest.SetFilter("Request Status", '=%1|=%2', TicketReservationRequest."Request Status"::REGISTERED, TicketReservationRequest."Request Status"::EXPIRED);
        TicketReservationRequest.SetFilter("Expires Date Time", '>%1 & <%2', CreateDateTime(0D, 0T), CurrentDateTime());
        TicketReservationRequest.ModifyAll("Expires Date Time", CurrentDateTime() + 3600 * 1000);
    end;

    local procedure ReserveAndConfirmOneTicket(ItemNo: Code[20]; var TempTicket: Record "NPR TM Ticket" temporary)
    var
        TicketApiLibrary: Codeunit "NPR Library - Ticket XML API";
        Token: Text[100];
        ResponseMessage: Text;
    begin
        _Assert.IsTrue(
            TicketApiLibrary.MakeReservation(1, ItemNo, 1, '', '', Token, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the reservation of T2', ResponseMessage));
        _Assert.IsTrue(
            TicketApiLibrary.ConfirmTicketReservation(Token, '', ExternalOrderNoTok, '', TempTicket, ResponseMessage),
            StrSubstNo(SetupFailedLbl, 'the confirmation of T2', ResponseMessage));
        _Assert.IsTrue(TempTicket.FindFirst(), 'Setup: the confirmed T2 holds a ticket');
    end;

    local procedure GetPinCode(Ticket: Record "NPR TM Ticket"): Code[10]
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
    begin
        TicketReservationRequest.Get(Ticket."Ticket Reservation Entry No.");
        exit(TicketReservationRequest."Authorization Code");
    end;

    local procedure PostReservationOfOneTicket(ItemNo: Code[20]): JsonObject
    var
        TicketBom: Record "NPR TM Ticket Admission BOM";
        AdmissionScheduleEntry: Record "NPR TM Admis. Schedule Entry";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        LibraryTMReschedule: Codeunit "NPR Library - TM Reschedule";
        Lines: JsonArray;
        Body: JsonObject;
        QueryParameters: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
    begin
        TicketBom.SetFilter("Item No.", '=%1', ItemNo);
        TicketBom.FindFirst();
        AdmissionScheduleEntry.SetFilter("Admission Code", '=%1', TicketBom."Admission Code");
        AdmissionScheduleEntry.SetFilter("Admission Start Date", '=%1', Today());
        AdmissionScheduleEntry.SetFilter(Cancelled, '=%1', false);
        _Assert.IsTrue(AdmissionScheduleEntry.FindFirst(), 'Setup: the fixture must have a schedule entry for today.');

        LibraryTMReschedule.AddReserveLineTo(Lines, ItemNo, 1, TicketBom."Admission Code", AdmissionScheduleEntry."External Schedule Entry No.");
        Body.Add('reserve', Lines);
        exit(LibraryAPI.CallApi('POST', ReservationPathTok, Body, QueryParameters, Headers));
    end;

    local procedure AssertStaleTokenUntouched(Token: Text[100]; RowId: Text)
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        RowsKeptLbl: Label '%1: T1 keeps its request rows', Locked = true;
        RegisteredStatusLbl: Label '%1: request status of T1 row %2 is REGISTERED', Locked = true;
        TicketCountLbl: Label '%1: tickets of T1', Locked = true;
    begin
        TicketReservationRequest.SetFilter("Session Token ID", '=%1', Token);
        _Assert.IsTrue(TicketReservationRequest.FindSet(), StrSubstNo(RowsKeptLbl, RowId));
        repeat
            _Assert.AreEqual(TicketReservationRequest."Request Status"::REGISTERED, TicketReservationRequest."Request Status", StrSubstNo(RegisteredStatusLbl, RowId, TicketReservationRequest."Entry No."));
        until (TicketReservationRequest.Next() = 0);
        _Assert.AreEqual(2, CountTicketsOfToken(Token), StrSubstNo(TicketCountLbl, RowId));
    end;

    local procedure CountTicketsOfToken(Token: Text[100]) TicketCount: Integer
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
    begin
        TicketReservationRequest.SetFilter("Session Token ID", '=%1', Token);
        if (not TicketReservationRequest.FindSet()) then
            exit(0);
        repeat
            Ticket.SetFilter("Ticket Reservation Entry No.", '=%1', TicketReservationRequest."Entry No.");
            TicketCount += Ticket.Count();
        until (TicketReservationRequest.Next() = 0);
    end;

    local procedure CreatePosMasterData(var POSStore: Record "NPR POS Store"; var POSUnit: Record "NPR POS Unit")
    var
        POSSetup: Record "NPR POS Setup";
        POSPostingProfile: Record "NPR POS Posting Profile";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        LibraryPOSMasterData.CreatePOSUnit(POSUnit, POSStore.Code, POSPostingProfile.Code);
    end;

    local procedure UpdateItemForPOSSaleUsage(var Item: Record Item; POSUnit: Record "NPR POS Unit"; POSStore: Record "NPR POS Store")
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        POSStore.GetProfile(POSPostingProfile);
        Item.Validate("VAT Bus. Posting Gr. (Price)", POSPostingProfile."VAT Bus. Posting Group");
        Item."Price Includes VAT" := true;
        Item."Unit Price" := 1.23;
        Item."Unit Cost" := 1;
        Item.Modify();

        LibraryPOSMasterData.CreatePostingSetupForSaleItem(Item, POSUnit, POSStore);
    end;
}
