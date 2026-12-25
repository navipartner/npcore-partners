codeunit 85361 "NPR TM Ticket Notify Rem Test"
{
    Subtype = Test;

    var
        _PristineTimeZoneNo: Integer;
        _PristineTimeZoneCaptured: Boolean;
        _HolderConfirmCount: Integer;
        _HolderDialogCount: Integer;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WelcomeNotificationUsesServiceLocalTime()
    var
        Ticket: Record "NPR TM Ticket";
        TicketAccessEntry: Record "NPR TM Ticket Access Entry";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        ProfileLine: Record "NPR TM Notif. Profile Line";
        NotifyParticpt: Codeunit "NPR TM Ticket Notify Particpt.";
        TimeHelper: Codeunit "NPR TM TimeHelper";
        Assert: Codeunit "Assert";
        ProfileCode: Code[10];
        Expected: DateTime;
        Actual: DateTime;
    begin
        // [Scenario] A welcome reminder is scheduled on the service local wall clock, not on the clock of the session that creates it.

        // [GIVEN] A confirmed ticket whose admission carries a welcome profile without a time offset
        ProfileCode := CreateNotificationProfile(ProfileLine."Notification Trigger"::WELCOME, ProfileLine."Unit of Measure"::DAYS, 0);
        ArrangeConfirmedTicket(ProfileCode, Ticket, TicketAccessEntry);

        // [GIVEN] A service time zone which is hours away from the time zone of the session running the test
        // (must follow the arrange - see SetServiceTimeZoneToUtcPlus12)
        SetServiceTimeZoneToUtcPlus12();

        // [WHEN] The welcome reminder is created
        Expected := TimeHelper.GetLocalTimeForService();
        NotifyParticpt.CreateAdmissionWelcomeReminder(TicketAccessEntry, Ticket."External Member Card No.");

        // [THEN] The pending welcome notification is scheduled at the service local time
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', NotificationEntry."Ticket Trigger Type"::WELCOME);
        NotificationEntry.SetFilter("Notification Send Status", '=%1', NotificationEntry."Notification Send Status"::PENDING);
        Assert.IsTrue(NotificationEntry.FindFirst(), 'Expected a pending WELCOME notification entry.');

        Actual := CreateDateTime(NotificationEntry."Date To Notify", NotificationEntry."Time To Notify");
        RestoreServiceTimeZone();
        Assert.IsTrue(Abs(Actual - Expected) < 60000, StrSubstNo('Expected %1 to be within 60s of the service-local time %2.', Actual, Expected));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RevokeNotificationUsesServiceLocalTime()
    var
        Ticket: Record "NPR TM Ticket";
        TicketAccessEntry: Record "NPR TM Ticket Access Entry";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        ProfileLine: Record "NPR TM Notif. Profile Line";
        NotifyParticpt: Codeunit "NPR TM Ticket Notify Particpt.";
        TimeHelper: Codeunit "NPR TM TimeHelper";
        Assert: Codeunit "Assert";
        ProfileCode: Code[10];
        Expected: DateTime;
        Actual: DateTime;
    begin
        // [Scenario] A revoke notification is scheduled on the service local wall clock, not on the clock of the session that creates it.

        // [GIVEN] A confirmed ticket whose admission carries a revoke profile without a time offset
        ProfileCode := CreateNotificationProfile(ProfileLine."Notification Trigger"::REVOKE, ProfileLine."Unit of Measure"::DAYS, 0);
        ArrangeConfirmedTicket(ProfileCode, Ticket, TicketAccessEntry);

        // [GIVEN] A service time zone which is hours away from the time zone of the session running the test
        // (must follow the arrange - see SetServiceTimeZoneToUtcPlus12)
        SetServiceTimeZoneToUtcPlus12();

        // [WHEN] The revoke notification is created
        Expected := TimeHelper.GetLocalTimeForService();
        NotifyParticpt.CreateRevokeNotification(TicketAccessEntry);

        // [THEN] The pending cancellation notification is scheduled at the service local time
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', NotificationEntry."Ticket Trigger Type"::CANCEL_RESERVE);
        NotificationEntry.SetFilter("Notification Send Status", '=%1', NotificationEntry."Notification Send Status"::PENDING);
        Assert.IsTrue(NotificationEntry.FindFirst(), 'Expected a pending CANCEL_RESERVE (revoke) notification entry.');

        Actual := CreateDateTime(NotificationEntry."Date To Notify", NotificationEntry."Time To Notify");
        RestoreServiceTimeZone();
        Assert.IsTrue(Abs(Actual - Expected) < 60000, StrSubstNo('Expected %1 to be within 60s of the service-local time %2.', Actual, Expected));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReservationFallbackUsesServiceLocalTime()
    var
        Ticket: Record "NPR TM Ticket";
        TicketAccessEntry: Record "NPR TM Ticket Access Entry";
        DetTicketAccessEntry: Record "NPR TM Det. Ticket AccessEntry";
        AdmSchEntry: Record "NPR TM Admis. Schedule Entry";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        ProfileLine: Record "NPR TM Notif. Profile Line";
        NotifyParticpt: Codeunit "NPR TM Ticket Notify Particpt.";
        TimeHelper: Codeunit "NPR TM TimeHelper";
        Assert: Codeunit "Assert";
        ProfileCode: Code[10];
        Expected: DateTime;
        Actual: DateTime;
        FutureAdmissionStart: DateTime;
    begin
        // [Scenario] When a reservation reminder computes to a moment which has already passed, it is bumped to the service local wall clock rather than to the clock of the session that creates it.

        // [GIVEN] A confirmed reservation whose admission carries a reservation profile with a 48 hour lead time
        ProfileCode := CreateNotificationProfile(ProfileLine."Notification Trigger"::RESERVATION, ProfileLine."Unit of Measure"::HOURS, 48);
        ArrangeConfirmedReservationTicket(ProfileCode, Ticket, TicketAccessEntry);

        // [GIVEN] A service time zone which is hours away from the time zone of the session running the test
        // (must follow the arrange - see SetServiceTimeZoneToUtcPlus12)
        SetServiceTimeZoneToUtcPlus12();

        DetTicketAccessEntry.SetFilter("Ticket Access Entry No.", '=%1', TicketAccessEntry."Entry No.");
        DetTicketAccessEntry.SetFilter(Type, '=%1', DetTicketAccessEntry.Type::RESERVATION);
        Assert.IsTrue(DetTicketAccessEntry.FindFirst(), 'Expected a RESERVATION detail ticket access entry.');

        AdmSchEntry.SetFilter("External Schedule Entry No.", '=%1', DetTicketAccessEntry."External Adm. Sch. Entry No.");
        AdmSchEntry.SetFilter(Cancelled, '=%1', false);
        Assert.IsTrue(AdmSchEntry.FindLast(), 'Expected an admission schedule entry linked to the reservation.');

        // [GIVEN] The admission starts in two hours, which puts the 48 hour lead time 46 hours in the past
        Expected := TimeHelper.GetLocalTimeForService();
        FutureAdmissionStart := Expected + (2 * 3600 * 1000);
        AdmSchEntry."Admission Start Date" := DT2Date(FutureAdmissionStart);
        AdmSchEntry."Admission Start Time" := DT2Time(FutureAdmissionStart);
        AdmSchEntry.Modify();

        // [WHEN] The reservation reminder is created
        NotifyParticpt.CreateAdmissionReservationReminder(TicketAccessEntry, Ticket."External Member Card No.");

        // [THEN] The pending reservation notification is bumped to the service local time
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', NotificationEntry."Ticket Trigger Type"::RESERVE);
        NotificationEntry.SetFilter("Notification Send Status", '=%1', NotificationEntry."Notification Send Status"::PENDING);
        Assert.IsTrue(NotificationEntry.FindFirst(), 'Expected a pending RESERVE notification entry.');

        Actual := CreateDateTime(NotificationEntry."Date To Notify", NotificationEntry."Time To Notify");
        RestoreServiceTimeZone();
        Assert.IsTrue(Abs(Actual - Expected) < 60000, StrSubstNo('Expected %1 to be within 60s of the service-local time %2.', Actual, Expected));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnEachAdmissionUsesServiceLocalCreatedTime()
    var
        Ticket: Record "NPR TM Ticket";
        TicketAccessEntry: Record "NPR TM Ticket Access Entry";
        DetTicketAccessEntry: Record "NPR TM Det. Ticket AccessEntry";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        ProfileLine: Record "NPR TM Notif. Profile Line";
        NotifyParticpt: Codeunit "NPR TM Ticket Notify Particpt.";
        TimeHelper: Codeunit "NPR TM TimeHelper";
        Assert: Codeunit "Assert";
        ProfileCode: Code[10];
        NowAtService: DateTime;
        Expected: DateTime;
        Actual: DateTime;
    begin
        // [Scenario] A post admission reminder is offset from the service local rendering of the admission timestamp, not from the clock of the session that creates it.

        // [GIVEN] A confirmed ticket whose admission carries an on each admission profile with a one day offset
        ProfileCode := CreateNotificationProfile(ProfileLine."Notification Trigger"::ON_EACH_ADMISSION, ProfileLine."Unit of Measure"::DAYS, 1);
        ArrangeConfirmedTicket(ProfileCode, Ticket, TicketAccessEntry);

        // [GIVEN] A service time zone which is hours away from the time zone of the session running the test
        // (must follow the arrange - see SetServiceTimeZoneToUtcPlus12)
        SetServiceTimeZoneToUtcPlus12();

        // [GIVEN] The admission detail entry written by the ticket confirmation
        DetTicketAccessEntry.SetFilter("Ticket Access Entry No.", '=%1', TicketAccessEntry."Entry No.");
        DetTicketAccessEntry.SetFilter(Type, '=%1', DetTicketAccessEntry.Type::INITIAL_ENTRY);
        Assert.IsTrue(DetTicketAccessEntry.FindFirst(), 'Expected an INITIAL_ENTRY detail ticket access entry.');

        // [WHEN] The post admission notification is created
        NowAtService := TimeHelper.GetLocalTimeForService();
        // A one day offset keeps the wall clock time, so across a DST change it is not 24 hours
        Expected := CreateDateTime(CalcDate('<1D>', DT2Date(NowAtService)), DT2Time(NowAtService));
        NotifyParticpt.CreateOnAdmissionNotification(TicketAccessEntry, DetTicketAccessEntry, false);

        // [THEN] The pending notification is scheduled one day after the service local admission time
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', NotificationEntry."Ticket Trigger Type"::ADMIT);
        NotificationEntry.SetFilter("Notification Send Status", '=%1', NotificationEntry."Notification Send Status"::PENDING);
        Assert.IsTrue(NotificationEntry.FindFirst(), 'Expected a pending ADMIT notification entry.');

        Actual := CreateDateTime(NotificationEntry."Date To Notify", NotificationEntry."Time To Notify");
        RestoreServiceTimeZone();
        Assert.IsTrue(Abs(Actual - Expected) < 60000, StrSubstNo('Expected %1 to be within 60s of the service-local time %2.', Actual, Expected));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BatchPickupSelectsServiceLocalDueEntries()
    var
        Ticket: Record "NPR TM Ticket";
        TicketAccessEntry: Record "NPR TM Ticket Access Entry";
        DueEntry: Record "NPR TM Ticket Notif. Entry";
        NotDueEntry: Record "NPR TM Ticket Notif. Entry";
        ProfileLine: Record "NPR TM Notif. Profile Line";
        NotifyParticpt: Codeunit "NPR TM Ticket Notify Particpt.";
        TimeHelper: Codeunit "NPR TM TimeHelper";
        Assert: Codeunit "Assert";
        ProfileCode: Code[10];
        NowAtService: DateTime;
        DueEntryNo: Integer;
        NotDueEntryNo: Integer;
    begin
        // [Scenario] The batch job selects reminders whose notify moment has passed on the service clock, so the pickup filter reads the same basis that scheduling writes.

        // [GIVEN] A pending batch reminder
        ProfileCode := CreateNotificationProfile(ProfileLine."Notification Trigger"::WELCOME, ProfileLine."Unit of Measure"::DAYS, 0);
        ArrangeConfirmedTicket(ProfileCode, Ticket, TicketAccessEntry);

        // [GIVEN] A service time zone which is hours away from the time zone of the session running the test
        // (must follow the arrange - see SetServiceTimeZoneToUtcPlus12)
        SetServiceTimeZoneToUtcPlus12();

        DueEntryNo := NotifyParticpt.CreateAdmissionWelcomeReminder(TicketAccessEntry, Ticket."External Member Card No.");
        Assert.AreNotEqual(0, DueEntryNo, 'Expected the welcome reminder to be created.');

        DueEntry.Get(DueEntryNo);
        Assert.AreEqual(DueEntry."Notification Process Method"::BATCH, DueEntry."Notification Process Method", 'Expected reminder creation to default to the BATCH process method.');
        Assert.AreEqual(DueEntry."Notification Send Status"::PENDING, DueEntry."Notification Send Status", 'Expected a newly created reminder to start out PENDING.');

        // [GIVEN] Its notify moment is stamped a minute into the service local past, and a copy is stamped three hours into the service local future.
        // The moments are written here rather than derived from creation, so the assertions pin the pickup filter's own basis.
        NowAtService := TimeHelper.GetLocalTimeForService();
        SetNotifyMoment(DueEntryNo, NowAtService - 60000);
        NotDueEntryNo := CopyEntryWithNotifyMoment(DueEntryNo, NowAtService + (3 * 3600 * 1000));

        // [WHEN] The notification batch job runs
        Commit();
        if (not Codeunit.Run(Codeunit::"NPR TM Ticket Notify Particpt.")) then begin
            RestoreServiceTimeZoneAndCommit();
            Error(GetLastErrorText());
        end;

        // [THEN] The due reminder was selected for sending, and the one still ahead on the service clock was left alone
        DueEntry.Get(DueEntryNo);
        NotDueEntry.Get(NotDueEntryNo);
        RestoreServiceTimeZoneAndCommit();

        Assert.AreNotEqual(DueEntry."Notification Send Status"::PENDING, DueEntry."Notification Send Status",
            'A reminder due on the service clock stayed PENDING, so the pickup filter reads a different time basis.');
        Assert.AreEqual(NotDueEntry."Notification Send Status"::PENDING, NotDueEntry."Notification Send Status",
            'A reminder not yet due on the service clock was sent, so the pickup filter is not bounded by the notify moment.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StakeholderNotificationCarriesHolderNameAndItsAdmissionBomDescriptions()
    var
        Ticket: Record "NPR TM Ticket";
        Admission: Record "NPR TM Admission";
        AdmissionSchedule: Record "NPR TM Admis. Schedule";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        EntranceAdmissionCode: Code[20];
        EntranceScheduleCode: Code[20];
        TourAdmissionCode: Code[20];
        TourScheduleCode: Code[20];
        ItemNo: Code[20];
        ResponseMessage: Text;
    begin
        // [Scenario] The admit notification for the stakeholder of a ticket's second admission names the ticket holder, describes that admission's BOM line, and leaves the language blank so the stakeholder does not get the email in the holder's language.

        // [GIVEN] A ticket item with a default entrance admission and a guided tour admission, each BOM line with its own descriptions
        ItemNo := CreateTicketItem();
        EntranceAdmissionCode := CreateAdmissionWithAllDaySchedule(1000, EntranceScheduleCode);
        TourAdmissionCode := CreateAdmissionWithAllDaySchedule(1000, TourScheduleCode);
        CreateTicketBomLine(ItemNo, EntranceAdmissionCode, true, 'Museum entrance', 'Main hall');
        CreateTicketBomLine(ItemNo, TourAdmissionCode, false, 'Private guided tour', 'Dinosaur hall tour');

        // [GIVEN] The tour admission notifies its stakeholder when a ticket is admitted
        Admission.Get(TourAdmissionCode);
        Admission."Stakeholder (E-Mail/Phone No.)" := 'guide@example.com';
        Admission.Modify();
        AdmissionSchedule.Get(TourScheduleCode);
        AdmissionSchedule."Notify Stakeholder" := AdmissionSchedule."Notify Stakeholder"::ADMIT;
        AdmissionSchedule.Modify();

        // [GIVEN] A ticket confirmed for a holder who prefers another language
        ConfirmTicketForHolder(ItemNo, 'Hans Hansen', 'DAN', Ticket);

        // [WHEN] The ticket is admitted to the tour
        Assert.IsTrue(TicketApiLibrary.ValidateTicketArrival(Ticket."External Ticket No.", TourAdmissionCode, '', ResponseMessage), ResponseMessage);

        // [THEN] The stakeholder notification carries the holder name and the tour's BOM descriptions, and keeps its own recipient and a blank language
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Notification Trigger", '=%1', NotificationEntry."Notification Trigger"::STAKEHOLDER);
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', NotificationEntry."Ticket Trigger Type"::ADMIT);
        Assert.IsTrue(NotificationEntry.FindFirst(), 'Expected a stakeholder notification for the admission to the tour.');

        Assert.AreEqual('Hans Hansen', NotificationEntry."Ticket Holder Name", 'The stakeholder notification does not carry the ticket holder name.');
        Assert.AreEqual('Private guided tour', NotificationEntry."Ticket BOM Description", 'The BOM description does not come from the BOM line of the admission the notification is about.');
        Assert.AreEqual('Dinosaur hall tour', NotificationEntry."Ticket BOM Adm. Description", 'The BOM admission description does not come from the BOM line of the admission the notification is about.');
        Assert.AreEqual('', NotificationEntry."Ticket Holder Preferred Lang", 'The holder''s language was copied, so the stakeholder would get the email in the holder''s language.');
        Assert.AreEqual('guide@example.com', NotificationEntry."Notification Address", 'The stakeholder notification is not addressed to the stakeholder.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StakeholderSellOutNotificationCarriesTriggeringHolderNameAndBomDescriptions()
    var
        Ticket: Record "NPR TM Ticket";
        Admission: Record "NPR TM Admission";
        AdmissionSchedule: Record "NPR TM Admis. Schedule";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        TourAdmissionCode: Code[20];
        TourScheduleCode: Code[20];
        ItemNo: Code[20];
        ResponseMessage: Text;
    begin
        // [Scenario] The sell-out notification for the stakeholder names the holder of the ticket that filled the time slot and describes its BOM line.

        // [GIVEN] A guided tour that takes one admitted visitor per time slot and notifies its stakeholder when the slot is full
        ItemNo := CreateTicketItem();
        TourAdmissionCode := CreateAdmissionWithAllDaySchedule(1, TourScheduleCode);
        CreateTicketBomLine(ItemNo, TourAdmissionCode, true, 'Private guided tour', 'Dinosaur hall tour');

        Admission.Get(TourAdmissionCode);
        Admission."Stakeholder (E-Mail/Phone No.)" := 'guide@example.com';
        Admission.Modify();
        AdmissionSchedule.Get(TourScheduleCode);
        AdmissionSchedule."Notify Stakeholder On Sell-Out" := AdmissionSchedule."Notify Stakeholder On Sell-Out"::TICKET;
        AdmissionSchedule."Notify When Percentage Sold" := 100;
        AdmissionSchedule.Modify();

        // [GIVEN] A ticket confirmed for a holder
        ConfirmTicketForHolder(ItemNo, 'Hans Hansen', '', Ticket);

        // [WHEN] The ticket is admitted and fills the time slot
        Assert.IsTrue(TicketApiLibrary.ValidateTicketArrival(Ticket."External Ticket No.", TourAdmissionCode, '', ResponseMessage), ResponseMessage);

        // [THEN] The sell-out notification carries that ticket's holder name and BOM descriptions
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Notification Trigger", '=%1', NotificationEntry."Notification Trigger"::STAKEHOLDER);
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', NotificationEntry."Ticket Trigger Type"::SELLOUT);
        Assert.IsTrue(NotificationEntry.FindFirst(), 'Expected a stakeholder sell-out notification.');

        Assert.AreEqual('Hans Hansen', NotificationEntry."Ticket Holder Name", 'The sell-out notification does not carry the holder name of the ticket that filled the slot.');
        Assert.AreEqual('Private guided tour', NotificationEntry."Ticket BOM Description", 'The sell-out notification does not carry the BOM description.');
        Assert.AreEqual('Dinosaur hall tour', NotificationEntry."Ticket BOM Adm. Description", 'The sell-out notification does not carry the BOM admission description.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StakeholderJobNamesSellOutCreatedBeforeConfirm()
    var
        Ticket: Record "NPR TM Ticket";
        SellOutEntry: Record "NPR TM Ticket Notif. Entry";
        WaitingListEntry: Record "NPR TM Ticket Notif. Entry";
        Assert: Codeunit "Assert";
        Token: Text[100];
    begin
        // [Scenario] A tour that counts sold tickets is full as soon as its only seat is reserved, so its sell-out and waiting-list notifications are created before confirm sends the holder name. The stakeholder job puts the name on both before it sends them.

        // [GIVEN] The only seat of a tour that counts sold tickets is reserved, which fills the slot before the holder name is known
        ReserveOnlySeatOfSalesCountedTour(Token, Ticket);
        FindStakeholderEntry(Ticket, SellOutEntry."Ticket Trigger Type"::SELLOUT, SellOutEntry);
        FindStakeholderEntry(Ticket, WaitingListEntry."Ticket Trigger Type"::CAPACITY_TO_WL, WaitingListEntry);
        Assert.AreEqual('', SellOutEntry."Ticket Holder Name", 'Expected the sell-out to be created before the holder name is known.');

        // [WHEN] The booking is confirmed with the holder name, and the stakeholder job runs
        ConfirmBooking(Token, 'Hans Hansen', 'CORE2433-PAID');
        RunStakeholderJob();

        // [THEN] Both notifications are sent with the holder name
        SellOutEntry.Find();
        WaitingListEntry.Find();
        Assert.AreNotEqual(SellOutEntry."Notification Send Status"::PENDING, SellOutEntry."Notification Send Status", 'The stakeholder job did not send the sell-out notification.');
        Assert.AreEqual('Hans Hansen', SellOutEntry."Ticket Holder Name", 'The sell-out notification was sent without the holder name given at confirm.');
        Assert.AreEqual('Hans Hansen', WaitingListEntry."Ticket Holder Name", 'The waiting-list notification was sent without the holder name given at confirm.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StakeholderJobLeavesSentSellOutUnchanged()
    var
        Ticket: Record "NPR TM Ticket";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        Assert: Codeunit "Assert";
        Token: Text[100];
    begin
        // [Scenario] The stakeholder job sent the sell-out notification before the booking was confirmed. When the holder name arrives later, the job does not change the notification that was already sent.

        // [GIVEN] The only seat of a tour that counts sold tickets is reserved, and the stakeholder job sends the sell-out before the holder name is known
        ReserveOnlySeatOfSalesCountedTour(Token, Ticket);
        FindStakeholderEntry(Ticket, NotificationEntry."Ticket Trigger Type"::SELLOUT, NotificationEntry);
        RunStakeholderJob();
        NotificationEntry.Find();
        Assert.AreNotEqual(NotificationEntry."Notification Send Status"::PENDING, NotificationEntry."Notification Send Status", 'Expected the stakeholder job to send the sell-out.');

        // [WHEN] The booking is confirmed with the holder name, and the stakeholder job runs again
        ConfirmBooking(Token, 'Hans Hansen', 'CORE2433-PAID');
        RunStakeholderJob();

        // [THEN] The sent sell-out notification is not changed
        NotificationEntry.Find();
        Assert.AreEqual('', NotificationEntry."Ticket Holder Name", 'The stakeholder job changed a sell-out notification that was already sent.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SendNotificationActionResendsSellOutWithHolderName()
    var
        Ticket: Record "NPR TM Ticket";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        NotificationEntryPage: TestPage "NPR TM Ticket Notif. Entry";
        Assert: Codeunit "Assert";
        Token: Text[100];
    begin
        // [Scenario] The stakeholder job sent the sell-out notification before the booking was confirmed, so it went out without the holder name. When a user sends it again with the Send Notification action after confirm, the action puts the holder name on it before it sends it.

        // [GIVEN] The only seat of a tour that counts sold tickets is reserved, and the stakeholder job sends the sell-out before the holder name is known
        ReserveOnlySeatOfSalesCountedTour(Token, Ticket);
        FindStakeholderEntry(Ticket, NotificationEntry."Ticket Trigger Type"::SELLOUT, NotificationEntry);
        RunStakeholderJob();

        // [GIVEN] The booking is then confirmed with the holder name
        ConfirmBooking(Token, 'Hans Hansen', 'CORE2433-PAID');

        // [WHEN] A user sends the sell-out notification again with the Send Notification action
        NotificationEntryPage.OpenView();
        Assert.IsTrue(NotificationEntryPage.GoToRecord(NotificationEntry), 'The sell-out notification should be shown on the Ticket Notification Entry page.');
        NotificationEntryPage."Send Notification".Invoke();
        NotificationEntryPage.Close();

        // [THEN] The sell-out notification is sent again, now with the holder name
        NotificationEntry.Find();
        Assert.AreNotEqual(NotificationEntry."Notification Send Status"::PENDING, NotificationEntry."Notification Send Status", 'The Send Notification action did not send the sell-out notification.');
        Assert.AreEqual('Hans Hansen', NotificationEntry."Ticket Holder Name", 'The Send Notification action sent the sell-out notification again without the holder name given at confirm.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenTicketWithETicket_WhenCardBlockUnblock_ThenStoredTicketCardAndETicketUpdateFollow()
    var
        Ticket: Record "NPR TM Ticket";
        LibTicket: Codeunit "NPR Library - Ticket Module";
        LibReschedule: Codeunit "NPR Library - TM Reschedule";
        Assert: Codeunit "Assert";
        TicketCard: TestPage "NPR TM Ticket Card";
        LastEntryNo: Integer;
        TodayBeforeAction: Date;
        TodayAfterAction: Date;
        WorkDateBeforeTest: Date;
    begin
        // [SCENARIO] Block/Unblock Tickets on the Ticket Card flips the stored ticket, shows the new state on the card and queues a pending eTicket update with the matching void flag, also when another process blocked the ticket after the card was opened.

        WorkDateBeforeTest := WorkDate();

        // A block that straddles midnight has no single expected date, so that attempt is repeated on a fresh ticket
        repeat
            // [GIVEN] An issued ticket that is not blocked, with an eTicket whose create notification has no address, so the queued updates stay pending
            Ticket := LibTicket.CreateTicketIssuedToday(false);
            CreateETicketCreateEntry(Ticket."No.");
            LastEntryNo := LibReschedule.LastNotificationEntryNo();

            // [GIVEN] The work date differs from the session date, so a blocked date taken from the work date fails the assertions
            WorkDate(CalcDate('<-1D>', Today()));

            // [GIVEN] S2.a: the card of the ticket is open, and the ticket is not blocked and has no blocked date
            TicketCard.OpenView();
            Assert.IsTrue(TicketCard.GoToRecord(Ticket), 'The ticket should be shown on the Ticket Card.');

            // [WHEN] The user runs Block/Unblock Tickets on the card
            TodayBeforeAction := Today();
            TicketCard."Block/Unblock Tickets".Invoke();
            TodayAfterAction := Today();

            if (TodayAfterAction <> TodayBeforeAction) then
                TicketCard.Close();
        until (TodayAfterAction = TodayBeforeAction);

        // [THEN] The stored ticket and the card are blocked with today as blocked date, and a pending eTicket update that voids the eTicket is queued
        AssertStoredTicketAndCard(Ticket."No.", TicketCard, true, TodayBeforeAction, 'S2.a');
        AssertNewETicketUpdate(Ticket."No.", true, LastEntryNo, 'S2.a');

        // [GIVEN] S2.b: the same open card, now showing the ticket blocked with today as blocked date
        // [WHEN] The user runs Block/Unblock Tickets on the card again
        TicketCard."Block/Unblock Tickets".Invoke();

        // [THEN] The stored ticket and the card are unblocked with an empty blocked date, and a pending eTicket update that does not void the eTicket is queued
        AssertStoredTicketAndCard(Ticket."No.", TicketCard, false, 0D, 'S2.b');
        AssertNewETicketUpdate(Ticket."No.", false, LastEntryNo, 'S2.b');

        // [GIVEN] S2.c: the open card shows the ticket unblocked, then another process blocks the stored ticket with today as blocked date, and the card is not refreshed
        Ticket.Get(Ticket."No.");
        Ticket.Blocked := true;
        Ticket."Blocked Date" := Today();
        Ticket.Modify();

        // [WHEN] The user runs Block/Unblock Tickets on the card that still shows the ticket unblocked
        TicketCard."Block/Unblock Tickets".Invoke();

        // [THEN] The stored ticket and the card are unblocked with an empty blocked date, and a pending eTicket update that does not void the eTicket is queued
        AssertStoredTicketAndCard(Ticket."No.", TicketCard, false, 0D, 'S2.c');
        AssertNewETicketUpdate(Ticket."No.", false, LastEntryNo, 'S2.c');
        TicketCard.Close();

        WorkDate(WorkDateBeforeTest);
    end;

    [Test]
    [HandlerFunctions('DeclineHolderChangeHandler,HolderDialogHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenSharedAndSingleReservation_WhenCardTicketHolder_ThenOnlySharedAsksFirst()
    var
        Assert: Codeunit "Assert";
    begin
        // [SCENARIO] Ticket Holder on the Ticket Card asks first when the reservation has more than one ticket, because the change applies to all of them.

        // [GIVEN] A reservation with two lines of one ticket, and a reservation with one line of two tickets
        // [WHEN] The user runs Ticket Holder on the card of a ticket of each and answers No
        InvokeTicketHolderOnCard(CreateReservedTicket(2, 1));
        InvokeTicketHolderOnCard(CreateReservedTicket(1, 2));

        // [THEN] The user was asked both times and the holder dialog did not open
        Assert.AreEqual(2, _HolderConfirmCount, 'The user should be asked when the reservation has two tickets.');
        Assert.AreEqual(0, _HolderDialogCount, 'The holder dialog should not open when the user answers No.');

        // [GIVEN] A reservation with one ticket
        // [WHEN] The user runs Ticket Holder on the card
        InvokeTicketHolderOnCard(CreateReservedTicket(1, 1));

        // [THEN] The holder dialog opened without a question
        Assert.AreEqual(2, _HolderConfirmCount, 'The user should not be asked when the reservation has one ticket.');
        Assert.AreEqual(1, _HolderDialogCount, 'The holder dialog should open for a reservation with one ticket.');
    end;

    [Test]
    [HandlerFunctions('AcceptHolderChangeHandler,TypeHolderAndCancelHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancelOnTicketHolderDialogLeavesEveryLineUnchanged()
    var
        FirstLine: Record "NPR TM Ticket Reservation Req.";
        SecondLine: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
    begin
        // [SCENARIO] Two tickets of one reservation have different holders. The user opens the Ticket Holder dialog, types another holder and attributes, and selects Cancel. No line changes.

        // [GIVEN] A reservation with two lines. Each line has its own holder and its own value for the first attribute
        Ticket := CreateReservationWithOwnHolders('1', FirstLine, SecondLine);

        // [GIVEN] The first line also has a date. It was saved in another time zone, so the dialog shows the day before
        SaveDateInOtherTimeZone(FirstLine);

        // [WHEN] The user types another holder, another value for the first attribute and the date that was saved, and selects Cancel
        InvokeTicketHolderOnCard(Ticket);

        // [THEN] Each line still has its own holder and attributes
        AssertOwnHolders('1', '2026-12-24', FirstLine, SecondLine);
    end;

    [Test]
    [HandlerFunctions('AcceptHolderChangeHandler,TypeHolderAndCloseHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ClosingTicketHolderDialogWithoutButtonPutsTypedHolderBack()
    var
        FirstLine: Record "NPR TM Ticket Reservation Req.";
        SecondLine: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
    begin
        // [SCENARIO] The user types another holder in the Ticket Holder dialog and closes it with the X or with Esc. The page saves the typed holder on the first line when it closes. The first line gets its own holder back.

        // [GIVEN] A reservation with two lines. Each line has its own holder. Only the second line has a value for the first attribute
        Ticket := CreateReservationWithOwnHolders('', FirstLine, SecondLine);

        // [WHEN] The user types another holder and a value for both attributes in the dialog, and closes it without a button
        InvokeTicketHolderOnCard(Ticket);

        // [THEN] Each line still has its own holder and attributes
        AssertOwnHolders('', '', FirstLine, SecondLine);
    end;

    [Test]
    [HandlerFunctions('AcceptHolderChangeHandler,TypeHolderAndConfirmHandler')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OkOnTicketHolderDialogCopiesTypedHolderToEveryLine()
    var
        FirstLine: Record "NPR TM Ticket Reservation Req.";
        SecondLine: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
    begin
        // [SCENARIO] Two tickets of one reservation have different holders. The user opens the Ticket Holder dialog, types another holder and attributes, and selects OK. Every line gets them.

        // [GIVEN] A reservation with two lines. Each line has its own holder and its own value for the first attribute, and no value for the second attribute
        Ticket := CreateReservationWithOwnHolders('1', FirstLine, SecondLine);

        // [WHEN] The user types another holder and a value for both attributes in the dialog, and selects OK
        InvokeTicketHolderOnCard(Ticket);

        // [THEN] Both lines have the typed holder and attributes
        AssertHolder(FirstLine, 'Carla Clausen', FirstLine."Notification Method"::SMS, '+4512345678', 'ENU', '3', '2026-12-25');
        AssertHolder(SecondLine, 'Carla Clausen', SecondLine."Notification Method"::SMS, '+4512345678', 'ENU', '3', '2026-12-25');
    end;

    // Call this AFTER the arrange helpers, never before: they go through the ticket library's CreateMinimalSetup,
    // which fits the service time zone to the session clock and would fit this one away again. A test that switched
    // the zone first would still pass, having compared the session clock against itself and asserted nothing.
    [Normal]
    local procedure SetServiceTimeZoneToUtcPlus12()
    var
        TicketSetup: Record "NPR TM Ticket Setup";
        TimeZone: Record "Time Zone";
    begin
        TimeZone.SetRange(ID, 'UTC+12');
        if (not TimeZone.FindFirst()) then
            Error('UTC+12 not found in the Time Zone table. This test requires a BC environment with standard timezone data.');

        if (not TicketSetup.Get()) then begin
            TicketSetup.Init();
            TicketSetup.Insert();
        end;

        // Capture the value from before any test in this codeunit touched it. Codeunit globals survive
        // between test methods, so under a runner that does not roll back this still holds the pristine
        // value instead of the UTC+12 an earlier test left behind.
        if (not _PristineTimeZoneCaptured) then begin
            _PristineTimeZoneNo := TicketSetup.ServiceTimeZoneNo;
            _PristineTimeZoneCaptured := true;
        end;

        TicketSetup.ServiceTimeZoneNo := TimeZone."No.";
        TicketSetup.Modify();
    end;

    [Normal]
    local procedure SetNotifyMoment(EntryNo: Integer; NotifyAt: DateTime)
    var
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
    begin
        NotificationEntry.Get(EntryNo);
        NotificationEntry."Date To Notify" := DT2Date(NotifyAt);
        NotificationEntry."Time To Notify" := DT2Time(NotifyAt);
        NotificationEntry.Modify();
    end;

    [Normal]
    local procedure CopyEntryWithNotifyMoment(SourceEntryNo: Integer; NotifyAt: DateTime) EntryNo: Integer
    var
        SourceEntry: Record "NPR TM Ticket Notif. Entry";
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
    begin
        SourceEntry.Get(SourceEntryNo);
        NotificationEntry := SourceEntry;
        NotificationEntry."Entry No." := 0;
        NotificationEntry."Date To Notify" := DT2Date(NotifyAt);
        NotificationEntry."Time To Notify" := DT2Time(NotifyAt);
        NotificationEntry."Notification Send Status" := NotificationEntry."Notification Send Status"::PENDING;
        NotificationEntry.Insert();
        EntryNo := NotificationEntry."Entry No.";
    end;

    [Normal]
    local procedure RestoreServiceTimeZone()
    var
        TicketSetup: Record "NPR TM Ticket Setup";
    begin
        if (not _PristineTimeZoneCaptured) then
            exit;

        if (not TicketSetup.Get()) then
            exit;

        TicketSetup.ServiceTimeZoneNo := _PristineTimeZoneNo;
        TicketSetup.Modify();
    end;

    [Normal]
    local procedure RestoreServiceTimeZoneAndCommit()
    begin
        // The batch pickup test commits before running the job, so its restore has to be committed too -
        // otherwise the rollback at test end would drop the restore and keep the committed UTC+12.
        RestoreServiceTimeZone();
        Commit();
    end;

    [Normal]
    local procedure CreateNotificationProfile(NotificationTrigger: Option; UnitOfMeasure: Option; Units: Integer) ProfileCode: Code[10]
    var
        LibTicket: Codeunit "NPR Library - Ticket Module";
        NotificationProfile: Record "NPR TM Notification Profile";
        ProfileLine: Record "NPR TM Notif. Profile Line";
    begin
        LibTicket.CreateMinimalSetup();
        ProfileCode := LibTicket.GenerateCode10();

        NotificationProfile.Init();
        NotificationProfile."Profile Code" := ProfileCode;
        NotificationProfile.Blocked := false;
        NotificationProfile.Insert();

        ProfileLine.Init();
        ProfileLine."Profile Code" := ProfileCode;
        ProfileLine."Line No." := 100;
        ProfileLine."Notification Trigger" := NotificationTrigger;
        ProfileLine."Unit of Measure" := UnitOfMeasure;
        ProfileLine.Units := Units;
        ProfileLine.Blocked := false;
        ProfileLine.Insert();
    end;

    [Normal]
    local procedure ArrangeConfirmedTicket(ProfileCode: Code[10]; var Ticket: Record "NPR TM Ticket"; var TicketAccessEntry: Record "NPR TM Ticket Access Entry")
    var
        LibTicket: Codeunit "NPR Library - Ticket Module";
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        Admission: Record "NPR TM Admission";
        AdmissionSchedule: Record "NPR TM Admis. Schedule";
        ScheduleLine: Record "NPR TM Admis. Schedule Lines";
        TicketType: Record "NPR TM Ticket Type";
        TicketBom: Record "NPR TM Ticket Admission BOM";
        ScheduleManager: Codeunit "NPR TM Admission Sch. Mgt.";
        TmpCreatedTickets: Record "NPR TM Ticket" temporary;
        AdmissionCode: Code[20];
        ScheduleCode: Code[20];
        ItemNo: Code[20];
        TicketTypeCode: Code[10];
        ResponseToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        LibTicket.CreateMinimalSetup();

        TicketTypeCode := LibTicket.CreateTicketType(LibTicket.GenerateCode10(), '<+7D>', 0, TicketType."Admission Registration"::INDIVIDUAL, "NPR TM ActivationMethod_Type"::SCAN, TicketType."Ticket Entry Validation"::SINGLE, TicketType."Ticket Configuration Source"::TICKET_BOM);
        AdmissionCode := LibTicket.CreateAdmissionCode(LibTicket.GenerateCode20(), Admission.Type::LOCATION, Admission."Capacity Limits By"::OVERRIDE, Admission."Default Schedule"::TODAY, '', '');
        ScheduleCode := LibTicket.CreateSchedule(LibTicket.GenerateCode20(), AdmissionSchedule."Schedule Type"::LOCATION, AdmissionSchedule."Admission Is"::OPEN, Today(), AdmissionSchedule."Recurrence Until Pattern"::NO_END_DATE, 000000.010T, 235959.990T, true, true, true, true, true, true, true, '');
        LibTicket.CreateScheduleLine(AdmissionCode, ScheduleCode, 1, false, 1000, ScheduleLine."Capacity Control"::ADMITTED, '<+5D>', 0, 0, '');

        ItemNo := LibTicket.CreateItem('', TicketTypeCode, 100);
        LibTicket.CreateTicketBOM(ItemNo, '', AdmissionCode, '', 1, true, '<+7D>', 0, "NPR TM ActivationMethod_Bom"::SCAN, TicketBom."Admission Entry Validation"::SINGLE);

        ScheduleManager.CreateAdmissionScheduleTestFramework(AdmissionCode, true, Today());

        TicketBom.Get(ItemNo, '', AdmissionCode);
        TicketBom."Notification Profile Code" := ProfileCode;
        TicketBom.Modify();

        ApiOk := TicketApiLibrary.MakeReservation(1, ItemNo, 1, '', '', ResponseToken, ResponseMessage);
        Assert.IsTrue(ApiOk, ResponseMessage);

        ApiOk := TicketApiLibrary.ConfirmTicketReservation(ResponseToken, 'test@navipartner.com', 'TM-NOTIFY-REM-TEST', '', TmpCreatedTickets, ResponseMessage);
        Assert.IsTrue(ApiOk, ResponseMessage);

        TmpCreatedTickets.FindFirst();
        Ticket.Get(TmpCreatedTickets."No.");

        TicketAccessEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        Assert.IsTrue(TicketAccessEntry.FindFirst(), 'Expected a ticket access entry for the confirmed ticket.');
    end;

    [Normal]
    local procedure ArrangeConfirmedReservationTicket(ProfileCode: Code[10]; var Ticket: Record "NPR TM Ticket"; var TicketAccessEntry: Record "NPR TM Ticket Access Entry")
    var
        LibTicket: Codeunit "NPR Library - Ticket Module";
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        Admission: Record "NPR TM Admission";
        AdmissionSchedule: Record "NPR TM Admis. Schedule";
        ScheduleLine: Record "NPR TM Admis. Schedule Lines";
        AdmissionScheduleEntry: Record "NPR TM Admis. Schedule Entry";
        TicketType: Record "NPR TM Ticket Type";
        TicketBom: Record "NPR TM Ticket Admission BOM";
        ScheduleManager: Codeunit "NPR TM Admission Sch. Mgt.";
        TmpCreatedTickets: Record "NPR TM Ticket" temporary;
        AdmissionCode: Code[20];
        ScheduleCode: Code[20];
        ItemNo: Code[20];
        TicketTypeCode: Code[10];
        ReservationDate: Date;
        ResponseToken: Text[100];
        ResponseMessage: Text;
        ApiOk: Boolean;
    begin
        // Only a reservation type admission (OCCASION with Default Schedule::SCHEDULE_ENTRY) yields a RESERVATION detail entry.
        LibTicket.CreateMinimalSetup();

        TicketTypeCode := LibTicket.CreateTicketType(LibTicket.GenerateCode10(), '<+7D>', 0, TicketType."Admission Registration"::INDIVIDUAL, "NPR TM ActivationMethod_Type"::SCAN, TicketType."Ticket Entry Validation"::SINGLE, TicketType."Ticket Configuration Source"::TICKET_BOM);
        AdmissionCode := LibTicket.CreateAdmissionCodeReservation(LibTicket.GenerateCode20(), Admission.Type::OCCASION, Admission."Capacity Limits By"::OVERRIDE, Admission."Default Schedule"::SCHEDULE_ENTRY, '', '', '<+5D>');
        ScheduleCode := LibTicket.CreateSchedule(LibTicket.GenerateCode20(), AdmissionSchedule."Schedule Type"::"EVENT", AdmissionSchedule."Admission Is"::OPEN, Today(), AdmissionSchedule."Recurrence Until Pattern"::NO_END_DATE, 103000T, 120000T, true, true, true, true, true, true, true, '');
        LibTicket.CreateScheduleLine(AdmissionCode, ScheduleCode, 1, false, 1000, ScheduleLine."Capacity Control"::ADMITTED, '<+5D>', 0, 0, '');

        ItemNo := LibTicket.CreateItem('', TicketTypeCode, 100);
        LibTicket.CreateTicketBOM(ItemNo, '', AdmissionCode, '', 1, true, '<+7D>', 0, "NPR TM ActivationMethod_Bom"::SCAN, TicketBom."Admission Entry Validation"::SINGLE);

        ReservationDate := CalcDate('<+1D>', Today());
        ScheduleManager.CreateAdmissionScheduleTestFramework(AdmissionCode, true, ReservationDate);

        TicketBom.Get(ItemNo, '', AdmissionCode);
        TicketBom."Notification Profile Code" := ProfileCode;
        TicketBom.Modify();

        AdmissionScheduleEntry.SetFilter("Admission Code", '=%1', AdmissionCode);
        AdmissionScheduleEntry.SetFilter("Admission Start Date", '=%1', ReservationDate);
        AdmissionScheduleEntry.SetFilter(Cancelled, '=%1', false);
        Assert.IsTrue(AdmissionScheduleEntry.FindFirst(), 'Expected an admission schedule entry for the reservation date.');

        ApiOk := TicketApiLibrary.MakeReservation(1, ItemNo, 1, AdmissionScheduleEntry."External Schedule Entry No.", '', '', ResponseToken, ResponseMessage);
        Assert.IsTrue(ApiOk, ResponseMessage);

        ApiOk := TicketApiLibrary.ConfirmTicketReservation(ResponseToken, 'test@navipartner.com', 'TM-NOTIFY-REM-TEST', '', TmpCreatedTickets, ResponseMessage);
        Assert.IsTrue(ApiOk, ResponseMessage);

        TmpCreatedTickets.FindFirst();
        Ticket.Get(TmpCreatedTickets."No.");

        TicketAccessEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        Assert.IsTrue(TicketAccessEntry.FindFirst(), 'Expected a ticket access entry for the confirmed ticket.');
    end;

    [Normal]
    local procedure CreateTicketItem() ItemNo: Code[20]
    var
        LibTicket: Codeunit "NPR Library - Ticket Module";
        TicketType: Record "NPR TM Ticket Type";
        TicketTypeCode: Code[10];
    begin
        LibTicket.CreateMinimalSetup();
        TicketTypeCode := LibTicket.CreateTicketType(LibTicket.GenerateCode10(), '<+7D>', 0, TicketType."Admission Registration"::INDIVIDUAL, "NPR TM ActivationMethod_Type"::SCAN, TicketType."Ticket Entry Validation"::SINGLE, TicketType."Ticket Configuration Source"::TICKET_BOM);
        ItemNo := LibTicket.CreateItem('', TicketTypeCode, 100);
    end;

    [Normal]
    local procedure CreateAdmissionWithAllDaySchedule(MaxCapacity: Integer; var ScheduleCode: Code[20]) AdmissionCode: Code[20]
    var
        LibTicket: Codeunit "NPR Library - Ticket Module";
        Admission: Record "NPR TM Admission";
        AdmissionSchedule: Record "NPR TM Admis. Schedule";
        ScheduleLine: Record "NPR TM Admis. Schedule Lines";
        ScheduleManager: Codeunit "NPR TM Admission Sch. Mgt.";
    begin
        AdmissionCode := LibTicket.CreateAdmissionCode(LibTicket.GenerateCode20(), Admission.Type::LOCATION, Admission."Capacity Limits By"::OVERRIDE, Admission."Default Schedule"::TODAY, '', '');
        ScheduleCode := LibTicket.CreateSchedule(LibTicket.GenerateCode20(), AdmissionSchedule."Schedule Type"::LOCATION, AdmissionSchedule."Admission Is"::OPEN, Today(), AdmissionSchedule."Recurrence Until Pattern"::NO_END_DATE, 000000.010T, 235959.990T, true, true, true, true, true, true, true, '');
        LibTicket.CreateScheduleLine(AdmissionCode, ScheduleCode, 1, false, MaxCapacity, ScheduleLine."Capacity Control"::ADMITTED, '<+5D>', 0, 0, '');
        ScheduleManager.CreateAdmissionScheduleTestFramework(AdmissionCode, true, Today());
    end;

    [Normal]
    local procedure CreateTicketBomLine(ItemNo: Code[20]; AdmissionCode: Code[20]; IsDefault: Boolean; BomDescription: Text[100]; AdmissionDescription: Text[50])
    var
        LibTicket: Codeunit "NPR Library - Ticket Module";
        TicketBom: Record "NPR TM Ticket Admission BOM";
    begin
        LibTicket.CreateTicketBOM(ItemNo, '', AdmissionCode, '', 1, IsDefault, '<+7D>', 0, "NPR TM ActivationMethod_Bom"::SCAN, TicketBom."Admission Entry Validation"::SINGLE);
        TicketBom.Get(ItemNo, '', AdmissionCode);
        TicketBom.Description := BomDescription;
        TicketBom."Admission Description" := AdmissionDescription;
        TicketBom.Modify();
    end;

    [Normal]
    local procedure ConfirmTicketForHolder(ItemNo: Code[20]; HolderName: Text[100]; HolderLanguage: Code[10]; var Ticket: Record "NPR TM Ticket")
    var
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        TempCreatedTickets: Record "NPR TM Ticket" temporary;
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        ResponseToken: Text[100];
        ResponseMessage: Text;
    begin
        Assert.IsTrue(TicketApiLibrary.MakeReservation(1, ItemNo, 1, '', '', ResponseToken, ResponseMessage), ResponseMessage);

        if (HolderLanguage <> '') then begin
            TicketReservationRequest.SetFilter("Session Token ID", '=%1', ResponseToken);
            TicketReservationRequest.ModifyAll(TicketHolderPreferredLanguage, HolderLanguage);
        end;

        Assert.IsTrue(TicketApiLibrary.ConfirmTicketReservation(ResponseToken, 'visitor@example.com', 'TM-STAKEHOLDER-TEST', HolderName, '', TempCreatedTickets, ResponseMessage), ResponseMessage);

        TempCreatedTickets.FindFirst();
        Ticket.Get(TempCreatedTickets."No.");
    end;

    [Normal]
    local procedure ReserveOnlySeatOfSalesCountedTour(var Token: Text[100]; var Ticket: Record "NPR TM Ticket")
    var
        Admission: Record "NPR TM Admission";
        AdmissionSchedule: Record "NPR TM Admis. Schedule";
        ScheduleLine: Record "NPR TM Admis. Schedule Lines";
        WaitingListSetup: Record "NPR TM Waiting List Setup";
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        LibTicket: Codeunit "NPR Library - Ticket Module";
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        TourAdmissionCode: Code[20];
        TourScheduleCode: Code[20];
        ItemNo: Code[20];
        ResponseMessage: Text;
    begin
        ItemNo := CreateTicketItem();
        TourAdmissionCode := CreateAdmissionWithAllDaySchedule(1, TourScheduleCode);
        ScheduleLine.Get(TourAdmissionCode, TourScheduleCode);
        ScheduleLine."Capacity Control" := ScheduleLine."Capacity Control"::SALES;
        ScheduleLine.Modify();
        CreateTicketBomLine(ItemNo, TourAdmissionCode, true, 'Private guided tour', 'Dinosaur hall tour');

        WaitingListSetup.Code := LibTicket.GenerateCode10();
        WaitingListSetup.Insert();

        Admission.Get(TourAdmissionCode);
        Admission."Stakeholder (E-Mail/Phone No.)" := 'guide@example.com';
        Admission."Waiting List Setup Code" := WaitingListSetup.Code;
        Admission.Modify();
        AdmissionSchedule.Get(TourScheduleCode);
        AdmissionSchedule."Notify Stakeholder On Sell-Out" := AdmissionSchedule."Notify Stakeholder On Sell-Out"::BOTH;
        AdmissionSchedule."Notify When Percentage Sold" := 100;
        AdmissionSchedule.Modify();

        Assert.IsTrue(TicketApiLibrary.MakeReservation(1, ItemNo, 1, '', '', Token, ResponseMessage), ResponseMessage);

        TicketReservationRequest.SetFilter("Session Token ID", '=%1', Token);
        TicketReservationRequest.FindFirst();
        Ticket.SetFilter("Ticket Reservation Entry No.", '=%1', TicketReservationRequest."Entry No.");
        Ticket.FindFirst();
    end;

    [Normal]
    local procedure FindStakeholderEntry(Ticket: Record "NPR TM Ticket"; TicketTriggerType: Enum "NPR TM Not. Trigger Type"; var NotificationEntry: Record "NPR TM Ticket Notif. Entry")
    var
        Assert: Codeunit "Assert";
    begin
        NotificationEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        NotificationEntry.SetFilter("Notification Trigger", '=%1', NotificationEntry."Notification Trigger"::STAKEHOLDER);
        NotificationEntry.SetFilter("Ticket Trigger Type", '=%1', TicketTriggerType);
        Assert.IsTrue(NotificationEntry.FindFirst(), StrSubstNo('Expected a stakeholder %1 notification when the reservation filled the slot.', TicketTriggerType));
    end;

    [Normal]
    local procedure ConfirmBooking(Token: Text[100]; HolderName: Text[100]; PaymentReference: Code[20])
    var
        TicketRequestManager: Codeunit "NPR TM Ticket Request Manager";
        Assert: Codeunit "Assert";
        ResponseCode: Code[10];
        ResponseMessage: Text;
    begin
        Assert.IsTrue(TicketRequestManager.SetReservationRequestExtraInfo(Token, 'visitor@example.com', PaymentReference, HolderName, ''), 'Could not store the holder details on the booking.');
        Assert.IsTrue(TicketRequestManager.ConfirmReservationRequest(Token, 0, ResponseCode, ResponseMessage), ResponseMessage);
    end;

    [Normal]
    local procedure RunStakeholderJob()
    begin
        Commit();
        if (not Codeunit.Run(Codeunit::"NPR TM Ticket Notify Particpt.")) then
            Error(GetLastErrorText());
    end;

    [Normal]
    local procedure CreateReservedTicket(LineCount: Integer; QuantityPerLine: Integer) Ticket: Record "NPR TM Ticket"
    var
        TempCreatedTickets: Record "NPR TM Ticket" temporary;
        LibTicket: Codeunit "NPR Library - Ticket Module";
        TicketApiLibrary: Codeunit "NPR Library-TicketXmlApiPublic";
        Assert: Codeunit "Assert";
        ResponseToken: Text[100];
        ResponseMessage: Text;
    begin
        Assert.IsTrue(TicketApiLibrary.MakeReservation(LineCount, LibTicket.CreateScenario_SmokeTest(), QuantityPerLine, '', '', ResponseToken, ResponseMessage), ResponseMessage);
        Assert.IsTrue(TicketApiLibrary.ConfirmTicketReservation(ResponseToken, '', 'TM-HOLDER-TEST', '', TempCreatedTickets, ResponseMessage), ResponseMessage);
        Assert.AreEqual(LineCount * QuantityPerLine, TempCreatedTickets.Count(), 'Unexpected number of tickets in the reservation.');

        TempCreatedTickets.FindFirst();
        Ticket.Get(TempCreatedTickets."No.");
    end;

    [Normal]
    local procedure InvokeTicketHolderOnCard(Ticket: Record "NPR TM Ticket")
    var
        Assert: Codeunit "Assert";
        TicketCard: TestPage "NPR TM Ticket Card";
    begin
        Commit();
        TicketCard.OpenView();
        Assert.IsTrue(TicketCard.GoToRecord(Ticket), 'The ticket should be shown on the Ticket Card.');
        TicketCard.Ticketholder.Invoke();
        TicketCard.Close();
    end;

    [ConfirmHandler]
    procedure DeclineHolderChangeHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        _HolderConfirmCount += 1;
        Reply := false;
    end;

    [ModalPageHandler]
    procedure HolderDialogHandler(var AcquireParticipant: TestPage "NPR TM Acquire Participant")
    begin
        _HolderDialogCount += 1;
        AcquireParticipant.OK().Invoke();
    end;

    [Normal]
    local procedure CreateReservationWithOwnHolders(FirstLineAttribute: Text[250]; var FirstLine: Record "NPR TM Ticket Reservation Req."; var SecondLine: Record "NPR TM Ticket Reservation Req.") Ticket: Record "NPR TM Ticket"
    var
        Attribute: Record "NPR Attribute";
        LibTicket: Codeunit "NPR Library - Ticket Module";
    begin
        Attribute.Get(LibTicket.CreateAttribute('TM', 1, 'Companions'));
        Attribute."Value Datatype" := Attribute."Value Datatype"::DT_INTEGER;
        Attribute.Modify();
        LibTicket.CreateAttributeTableLink(Attribute.Code, Database::"NPR TM Ticket Reservation Req.", 1);
        Attribute.Get(LibTicket.CreateAttribute('TM', 2, 'Visit Date'));
        Attribute."Value Datatype" := Attribute."Value Datatype"::DT_DATE;
        Attribute.Modify();
        LibTicket.CreateAttributeTableLink(Attribute.Code, Database::"NPR TM Ticket Reservation Req.", 2);

        Ticket := CreateReservedTicket(2, 1);
        FirstLine.Get(Ticket."Ticket Reservation Entry No.");
        FirstLine.SetCurrentKey("Session Token ID");
        FirstLine.SetFilter("Session Token ID", '=%1', FirstLine."Session Token ID");
        FirstLine.FindFirst();
        SecondLine.Copy(FirstLine);
        SecondLine.FindLast();

        SetHolder(FirstLine, 'Anna Andersen', 'anna@example.com', 'DAN', FirstLineAttribute);
        SetHolder(SecondLine, 'Bo Berg', 'bo@example.com', 'DEU', '2');
    end;

    [Normal]
    local procedure SetHolder(Line: Record "NPR TM Ticket Reservation Req."; HolderName: Text[100]; EMail: Text[100]; LanguageCode: Code[10]; FirstAttribute: Text[250])
    var
        AttributeManagement: Codeunit "NPR Attribute Management";
    begin
        Line.TicketHolderName := HolderName;
        Line."Notification Method" := Line."Notification Method"::EMAIL;
        Line."Notification Address" := EMail;
        Line.TicketHolderPreferredLanguage := LanguageCode;
        Line.Modify();

        AttributeManagement.SetEntryAttributeValue(Database::"NPR TM Ticket Reservation Req.", 1, Line."Entry No.", FirstAttribute);
    end;

    [Normal]
    local procedure SaveDateInOtherTimeZone(Line: Record "NPR TM Ticket Reservation Req.")
    var
        AttributeValue: Record "NPR Attribute Value Set";
        AttributeManagement: Codeunit "NPR Attribute Management";
        AttributeSetID: Integer;
        DateText: Text[250];
    begin
        DateText := Format(20261225D);
        AttributeManagement.SetEntryAttributeValue(Database::"NPR TM Ticket Reservation Req.", 2, Line."Entry No.", DateText);

        AttributeManagement.GetAttributeSetID(Format(Line."Entry No.", 0, '<integer>'), Database::"NPR TM Ticket Reservation Req.", AttributeSetID);
        AttributeValue.Get(AttributeSetID, 'TM-2');
        AttributeValue."Datetime Value" := CreateDateTime(20261224D, 190000T);
        AttributeValue.Modify();
    end;

    [Normal]
    local procedure AssertOwnHolders(FirstLineAttribute: Text; FirstLineDate: Text; FirstLine: Record "NPR TM Ticket Reservation Req."; SecondLine: Record "NPR TM Ticket Reservation Req.")
    begin
        AssertHolder(SecondLine, 'Bo Berg', SecondLine."Notification Method"::EMAIL, 'bo@example.com', 'DEU', '2', '');
        AssertHolder(FirstLine, 'Anna Andersen', FirstLine."Notification Method"::EMAIL, 'anna@example.com', 'DAN', FirstLineAttribute, FirstLineDate);
    end;

    [Normal]
    local procedure AssertHolder(Line: Record "NPR TM Ticket Reservation Req."; HolderName: Text; NotificationMethod: Enum "NPR TM NotificationMethod"; NotificationAddress: Text; LanguageCode: Code[10]; FirstAttribute: Text; SecondAttribute: Text)
    var
        AttributeManagement: Codeunit "NPR Attribute Management";
        Assert: Codeunit "Assert";
        AttributeValue: array[40] of Text[250];
        WrongValueLbl: Label 'Reservation line %1 has the wrong %2', Locked = true;
    begin
        Line.Get(Line."Entry No.");
        AttributeManagement.GetEntryAttributeValue(AttributeValue, Database::"NPR TM Ticket Reservation Req.", Line."Entry No.");

        Assert.AreEqual(HolderName, Line.TicketHolderName, StrSubstNo(WrongValueLbl, Line."Ext. Line Reference No.", 'holder name'));
        Assert.AreEqual(NotificationMethod, Line."Notification Method", StrSubstNo(WrongValueLbl, Line."Ext. Line Reference No.", 'notification method'));
        Assert.AreEqual(NotificationAddress, Line."Notification Address", StrSubstNo(WrongValueLbl, Line."Ext. Line Reference No.", 'notification address'));
        Assert.AreEqual(LanguageCode, Line.TicketHolderPreferredLanguage, StrSubstNo(WrongValueLbl, Line."Ext. Line Reference No.", 'language'));
        Assert.AreEqual(FirstAttribute, AttributeValue[1], StrSubstNo(WrongValueLbl, Line."Ext. Line Reference No.", 'first attribute'));
        Assert.AreEqual(SecondAttribute, AttributeValue[2], StrSubstNo(WrongValueLbl, Line."Ext. Line Reference No.", 'second attribute'));
    end;

    [Normal]
    local procedure TypeHolder(var AcquireParticipant: TestPage "NPR TM Acquire Participant")
    begin
        AcquireParticipant.TicketHolderName.SetValue('Carla Clausen');
        AcquireParticipant."Notification Method".SetValue("NPR TM NotificationMethod"::SMS);
        AcquireParticipant."Notification Address".SetValue('+4512345678');
        AcquireParticipant.TicketHolderPreferredLang.SetValue('ENU');
        AcquireParticipant.NPRAttrTextArray_01.SetValue('3');
        AcquireParticipant.NPRAttrTextArray_02.SetValue(Format(20261225D));
    end;

    [ConfirmHandler]
    procedure AcceptHolderChangeHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        Reply := true;
    end;

    [ModalPageHandler]
    procedure TypeHolderAndCancelHandler(var AcquireParticipant: TestPage "NPR TM Acquire Participant")
    begin
        TypeHolder(AcquireParticipant);
        AcquireParticipant.Cancel().Invoke();
    end;

    [ModalPageHandler]
    procedure TypeHolderAndCloseHandler(var AcquireParticipant: TestPage "NPR TM Acquire Participant")
    begin
        TypeHolder(AcquireParticipant);
    end;

    [ModalPageHandler]
    procedure TypeHolderAndConfirmHandler(var AcquireParticipant: TestPage "NPR TM Acquire Participant")
    begin
        TypeHolder(AcquireParticipant);
        AcquireParticipant.OK().Invoke();
    end;

    [Normal]
    local procedure CreateETicketCreateEntry(TicketNo: Code[20])
    var
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
    begin
        NotificationEntry.Init();
        NotificationEntry."Entry No." := 0;
        NotificationEntry."Ticket No." := TicketNo;
        NotificationEntry."Notification Trigger" := NotificationEntry."Notification Trigger"::ETICKET_CREATE;
        NotificationEntry."Notification Address" := '';
        NotificationEntry.Insert();
    end;

    [Normal]
    local procedure AssertStoredTicketAndCard(TicketNo: Code[20]; var TicketCard: TestPage "NPR TM Ticket Card"; ExpectedBlocked: Boolean; ExpectedBlockedDate: Date; RowId: Text)
    var
        Ticket: Record "NPR TM Ticket";
        Assert: Codeunit "Assert";
        StoredBlockedLbl: Label '%1: stored Blocked of ticket %2', Locked = true;
        StoredBlockedDateLbl: Label '%1: stored Blocked Date of ticket %2', Locked = true;
        CardBlockedLbl: Label '%1: Blocked shown on the Ticket Card of ticket %2', Locked = true;
        CardBlockedDateLbl: Label '%1: Blocked Date shown on the Ticket Card of ticket %2', Locked = true;
    begin
        Ticket.Get(TicketNo);
        Assert.AreEqual(ExpectedBlocked, Ticket.Blocked, StrSubstNo(StoredBlockedLbl, RowId, TicketNo));
        Assert.AreEqual(ExpectedBlockedDate, Ticket."Blocked Date", StrSubstNo(StoredBlockedDateLbl, RowId, TicketNo));
        Assert.AreEqual(ExpectedBlocked, TicketCard.Blocked.AsBoolean(), StrSubstNo(CardBlockedLbl, RowId, TicketNo));
        Assert.AreEqual(ExpectedBlockedDate, TicketCard."Blocked Date".AsDate(), StrSubstNo(CardBlockedDateLbl, RowId, TicketNo));
    end;

    [Normal]
    local procedure AssertNewETicketUpdate(TicketNo: Code[20]; ExpectedVoided: Boolean; var LastEntryNo: Integer; RowId: Text)
    var
        NotificationEntry: Record "NPR TM Ticket Notif. Entry";
        Assert: Codeunit "Assert";
        UpdateCountLbl: Label '%1: number of new eTicket updates queued for ticket %2', Locked = true;
        UpdateVoidedLbl: Label '%1: Voided of the new eTicket update %2 for ticket %3', Locked = true;
        UpdateSendStatusLbl: Label '%1: send status of the new eTicket update %2 for ticket %3', Locked = true;
        LibReschedule: Codeunit "NPR Library - TM Reschedule";
    begin
        NotificationEntry.SetFilter("Entry No.", '>%1', LastEntryNo);
        NotificationEntry.SetFilter("Ticket No.", '=%1', TicketNo);
        NotificationEntry.SetFilter("Notification Trigger", '=%1', NotificationEntry."Notification Trigger"::ETICKET_UPDATE);
        Assert.AreEqual(1, NotificationEntry.Count(), StrSubstNo(UpdateCountLbl, RowId, TicketNo));

        NotificationEntry.FindFirst();
        Assert.AreEqual(ExpectedVoided, NotificationEntry.Voided, StrSubstNo(UpdateVoidedLbl, RowId, NotificationEntry."Entry No.", TicketNo));
        Assert.AreEqual(NotificationEntry."Notification Send Status"::PENDING, NotificationEntry."Notification Send Status", StrSubstNo(UpdateSendStatusLbl, RowId, NotificationEntry."Entry No.", TicketNo));

        LastEntryNo := LibReschedule.LastNotificationEntryNo();
    end;
}
