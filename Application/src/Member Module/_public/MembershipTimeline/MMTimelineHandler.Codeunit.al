codeunit 6151092 "NPR MMTimelineHandler"
{
    Access = Internal;
    internal procedure GetTimelineEvents(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        EventTypeInterface: Interface "NPR MMTimelineTypeInterface";
        TempTimelineEvent: Record "NPR MMTimelineEventBuffer" temporary;
        TimeLineEventType: Enum "NPR MMTimelineEventType";
        EventTypes: List of [Integer];
        EventType: Integer;
        InsertEvents: Boolean;
        EventCounter: Integer;
    begin

        GetAllCoreTimelineEventsWorker(MembershipEntryNo, TimelineEvents);

        // The core collectors skip numbers, so PTE events continue after the last number, not after the count.
        TimelineEvents.Reset();
        EventCounter := 0;
        if (TimelineEvents.FindLast()) then
            EventCounter := TimelineEvents.EntryNo;

        // Ask each event type to collect events for the type it represents. 
        // The events are inserted into the timeline buffer with basic information like event type, date time, and source system id filled in. 
        // Title and details are left blank for now and will be filled in the DescribeEvent call later. 
        // PTE can do the full insert / describe in the CollectEvent call if they want to, 
        // but this pattern allows for better separation of concerns where;  
        // - CollectEvent is responsible for collecting events of a certain type and 
        // - DescribeEvent is responsible for describing how those events should look on the timeline.
        EventTypes := "NPR MMTimelineEventType".Ordinals();
        foreach EventType in EventTypes do begin
            TimeLineEventType := Enum::"NPR MMTimelineEventType".FromInteger(EventType);

            EventTypeInterface := TimeLineEventType; // interface implemented by enum value

            TempTimelineEvent.Reset();
            TempTimelineEvent.DeleteAll();
            Clear(TempTimelineEvent);

            InsertEvents := false;
            TempTimelineEvent.EventType := TimeLineEventType;
            EventTypeInterface.CollectEvents(MembershipEntryNo, TempTimelineEvent, InsertEvents);

            if (InsertEvents) then begin
                TempTimelineEvent.Reset();
                TempTimelineEvent.SetFilter(EventType, '=%1', TimeLineEventType);
                if (TempTimelineEvent.FindSet()) then begin
                    repeat
                        EventCounter := EventCounter + 1;
                        TimelineEvents.TransferFields(TempTimelineEvent, false);
                        TimelineEvents.EntryNo := EventCounter;
                        TimelineEvents.SystemId := TempTimelineEvent.SystemId;
                        TimelineEvents.Insert();
                    until TempTimelineEvent.Next() = 0;
                end;
            end;
        end;

        // Core uses the DescribeEvent method to describe collected events so that they have title and details for the UI.
        TimelineEvents.Reset();
        if (TimelineEvents.FindSet()) then
            repeat
                EventTypeInterface := TimelineEvents.EventType;

                TempTimelineEvent.TransferFields(TimelineEvents, true);
                EventTypeInterface.DescribeEvent(TempTimelineEvent);

                TimelineEvents.Title := TempTimelineEvent.Title;
                TimelineEvents.Details := TempTimelineEvent.Details;
                if (not TimelineEvents.Modify()) then;

            until (TimelineEvents.Next() = 0);

    end;


    local procedure GetAllCoreTimelineEventsWorker(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        Membership: Record "NPR MM Membership";
    begin
        if (not Membership.Get(MembershipEntryNo)) then
            exit;

        CollectedMembershipEvents(MembershipEntryNo, TimelineEvents);
        CollectedMemberEvents(MembershipEntryNo, TimelineEvents);
        CollectedMemberCardEvents(MembershipEntryNo, TimelineEvents);
        CollectedSubscriptionEvents(MembershipEntryNo, TimelineEvents);
        CollectedMemberInfoChangeEvents(MembershipEntryNo, TimelineEvents);

    end;

    local procedure GetUserName(UserId: Guid): Text[100]
    var
        User: Record User;
    begin
        if (User.Get(UserId)) then begin
            if (User."Full Name" <> '') then
                exit(User."Full Name");
            exit(User."User Name");
        end;

        exit('--');
    end;

    local procedure GetUserName(UserName: Code[50]): Text[100]
    var
        User: Record User;
    begin
        User.SetRange("User Name", UserName);
        if (User.FindFirst()) then
            exit(GetUserName(User."User Security ID"));

        exit('--');
    end;

    local procedure CollectedMembershipEvents(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        MembershipEntry: Record "NPR MM Membership Entry";
        FirstUseEntry: Record "NPR MM Membership Entry";
        Membership: Record "NPR MM Membership";
        TimelineDescribeEvent: Codeunit "NPR MMTimelineDescribeEvent";
        CancelledFrom: Date;
        CancelledUntil: Date;
        SkipInsert: Boolean;
        HasFirstUseEntry: Boolean;
    begin
        if (not Membership.Get(MembershipEntryNo)) then
            exit;

        // Until its first use, a first-use entry has no period, so the issue event stands in for it.
        HasFirstUseEntry := FindFirstUseEntry(Membership."Entry No.", FirstUseEntry);

        TimelineEvents.EntryNo := 1;
        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_ISSUED;
        TimelineEvents.EventDateTime := DateTimeOrFallback(Membership.SystemCreatedAt, CreateDateTime(Membership."Issued Date", 0T));
        TimelineEvents.SourceTableId := Database::"NPR MM Membership";
        TimelineEvents.SourceSystemId := Membership.SystemId;
        if (HasFirstUseEntry) then begin
            TimelineEvents.SourceTableId := Database::"NPR MM Membership Entry";
            TimelineEvents.SourceSystemId := FirstUseEntry.SystemId;
        end;
        TimelineEvents.EventCreatedBy := GetUserName(Membership.SystemCreatedBy);
        TimelineEvents.Insert();

        MembershipEntry.SetFilter("Membership Entry No.", '=%1', Membership."Entry No.");
        if MembershipEntry.FindSet() then
            repeat
                SkipInsert := false;
                TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                TimelineEvents.EventDateTime := TimelineDescribeEvent.EntryCreatedAt(MembershipEntry);
                TimelineEvents.SourceTableId := Database::"NPR MM Membership Entry";
                TimelineEvents.SourceSystemId := MembershipEntry.SystemId;
                TimelineEvents.EventCreatedBy := GetUserName(MembershipEntry.SystemCreatedBy);

                case MembershipEntry."Original Context" of
                    MembershipEntry."Original Context"::New:
                        begin
                            TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_ACTIVATED;
                            SkipInsert := (HasFirstUseEntry and (MembershipEntry."Entry No." = FirstUseEntry."Entry No."));
                        end;

                    MembershipEntry."Original Context"::RENEW:
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_RENEWED;

                    MembershipEntry."Original Context"::UPGRADE:
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_UPGRADE;

                    MembershipEntry."Original Context"::EXTEND:
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_EXTEND;

                    MembershipEntry."Original Context"::CANCEL:
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_CANCEL;

                    MembershipEntry."Original Context"::AUTORENEW:
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_AUTORENEW;

                    MembershipEntry."Original Context"::FOREIGN:
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_FOREIGN;

                    else
                        SkipInsert := true;
                end;

                if (not SkipInsert) then
                    TimelineEvents.Insert();

                if (TimelineDescribeEvent.IsCancelled(MembershipEntry, CancelledFrom, CancelledUntil)) then begin
                    TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                    TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_CANCEL;
                    TimelineEvents.EventDateTime := DateTimeOrFallback(MembershipEntry.CancelledAt, MembershipEntry.SystemModifiedAt);
                    TimelineEvents.EventCreatedBy := CancelledBy(MembershipEntry);
                    TimelineEvents.Insert();
                end;

                // A regret blocks the entry, so Blocked At is the regret's time.
                if (MembershipEntry.Context <> MembershipEntry."Original Context") then begin
                    TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                    TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBERSHIP_REGRET;
                    TimelineEvents.EventDateTime := AddMilliseconds(DateTimeOrFallback(MembershipEntry."Blocked At", MembershipEntry.SystemModifiedAt), 100); // sorts after a cancel with the same timestamp
                    TimelineEvents.EventCreatedBy := RegrettedBy(MembershipEntry);
                    TimelineEvents.Insert();
                end;

            until MembershipEntry.Next() = 0;

    end;

    local procedure FindFirstUseEntry(MembershipEntryNo: Integer; var FirstUseEntry: Record "NPR MM Membership Entry"): Boolean
    begin
        FirstUseEntry.SetCurrentKey("Membership Entry No.");
        FirstUseEntry.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        FirstUseEntry.SetFilter("Original Context", '=%1', FirstUseEntry."Original Context"::NEW);
        FirstUseEntry.SetFilter("Activate On First Use", '=%1', true);
        FirstUseEntry.SetFilter("Valid From Date", '=%1', 0D);
        exit(FirstUseEntry.FindFirst());
    end;

    // Rows from before a timestamp field existed have it blank. That includes the platform's audit fields, which the upgrade that added them left blank.
    local procedure DateTimeOrFallback(DateTimeValue: DateTime; FallbackDateTime: DateTime): DateTime
    begin
        if (DateTimeValue <> 0DT) then
            exit(DateTimeValue);
        exit(FallbackDateTime);
    end;

    // Later changes to the entry overwrite its last modifier, but the cancel's link is written by the user who cancelled.
    local procedure CancelledBy(MembershipEntry: Record "NPR MM Membership Entry"): Text[100]
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
    begin
        MembershipEntryLink.SetCurrentKey("Membership Entry No.", Context);
        MembershipEntryLink.SetFilter("Membership Entry No.", '=%1', MembershipEntry."Entry No.");
        MembershipEntryLink.SetFilter(Context, '=%1', MembershipEntryLink.Context::CANCEL);
        MembershipEntryLink.SetLoadFields(SystemCreatedBy);
        if (MembershipEntryLink.FindLast()) then
            exit(GetUserName(MembershipEntryLink.SystemCreatedBy));
        exit(GetUserName(MembershipEntry.SystemModifiedBy));
    end;

    local procedure RegrettedBy(MembershipEntry: Record "NPR MM Membership Entry"): Text[100]
    begin
        if (MembershipEntry."Blocked By" <> '') then
            exit(GetUserName(MembershipEntry."Blocked By"));
        exit(GetUserName(MembershipEntry.SystemModifiedBy));
    end;

    // Arithmetic on 0DT raises an error.
    local procedure AddMilliseconds(DateTimeValue: DateTime; Milliseconds: Integer): DateTime
    begin
        if (DateTimeValue = 0DT) then
            exit(0DT);
        exit(DateTimeValue + Milliseconds);
    end;

    local procedure CollectedMemberEvents(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        MembershipRole: Record "NPR MM Membership Role";
        Member: Record "NPR MM Member";
        MemberImage: Record "NPR CloudflareMediaLink";
    begin
        MembershipRole.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        if MembershipRole.FindSet() then
            repeat
                if (Member.Get(MembershipRole."Member Entry No.")) then begin
                    TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                    TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBER_ADDED;
                    TimelineEvents.EventDateTime := AddMilliseconds(DateTimeOrFallback(Member.SystemCreatedAt, Member."Created Datetime"), 100); // sorts after the membership's issue event
                    TimelineEvents.SourceTableId := Database::"NPR MM Member";
                    TimelineEvents.SourceSystemId := Member.SystemId;
                    TimelineEvents.EventCreatedBy := GetUserName(Member.SystemCreatedBy);
                    TimelineEvents.Insert();

                    if (Member.Blocked) then begin
                        TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBER_LAST_BLOCKED;
                        TimelineEvents.EventDateTime := Member."Blocked At";
                        TimelineEvents.SourceTableId := Database::"NPR MM Member";
                        TimelineEvents.SourceSystemId := Member.SystemId;
                        TimelineEvents.EventCreatedBy := GetUserName(Member."Blocked By");
                        TimelineEvents.Insert();
                    end;

                    MemberImage.SetFilter(TableNumber, '=%1', Database::"NPR MM Member");
                    MemberImage.SetFilter(RecordId, '=%1', Member.SystemId);
                    if (MemberImage.FindFirst()) then begin
                        TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                        TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBER_IMAGE_ADDED;
                        TimelineEvents.EventDateTime := MemberImage.SystemCreatedAt;
                        TimelineEvents.SourceTableId := Database::"NPR CloudflareMediaLink";
                        TimelineEvents.SourceSystemId := MemberImage.SystemId;
                        TimelineEvents.EventCreatedBy := GetUserName(MemberImage.SystemCreatedBy);
                        TimelineEvents.Insert();

                        if (MemberImage.SystemModifiedAt <> MemberImage.SystemCreatedAt) then begin
                            TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                            TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBER_IMAGE_LAST_UPDATED;
                            TimelineEvents.EventDateTime := MemberImage.SystemModifiedAt;
                            TimelineEvents.SourceTableId := Database::"NPR CloudflareMediaLink";
                            TimelineEvents.SourceSystemId := MemberImage.SystemId;
                            TimelineEvents.EventCreatedBy := GetUserName(MemberImage.SystemModifiedBy);
                            TimelineEvents.Insert();
                        end;
                    end;
                end;
            until MembershipRole.Next() = 0;
    end;

    local procedure CollectedMemberCardEvents(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        MemberCard: Record "NPR MM Member Card";
    begin
        MemberCard.SetCurrentKey("Membership Entry No.");
        MemberCard.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        if MemberCard.FindSet() then
            repeat
                TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBER_CARD_ADDED;
                TimelineEvents.EventDateTime := MemberCard.SystemCreatedAt;
                TimelineEvents.SourceTableId := Database::"NPR MM Member Card";
                TimelineEvents.SourceSystemId := MemberCard.SystemId;
                TimelineEvents.EventCreatedBy := GetUserName(MemberCard.SystemCreatedBy);
                TimelineEvents.Insert();
            until MemberCard.Next() = 0;
    end;

    local procedure CollectedSubscriptionEvents(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        Subscription: Record "NPR MM Subscription";
        SubscriptionRequest: Record "NPR MM Subscr. Request";
        EventType: Enum "NPR MMTimelineEventType";
    begin
        Subscription.SetRange("Membership Entry No.", MembershipEntryNo);
        if not Subscription.FindSet() then
            exit;
        repeat
            SubscriptionRequest.SetRange("Subscription Entry No.", Subscription."Entry No.");
            SubscriptionRequest.SetRange(Reversed, false);
            if SubscriptionRequest.FindSet() then
                repeat
                    if (GetSubscriptionEventType(SubscriptionRequest.Type, EventType)) then begin
                        TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
                        TimelineEvents.EventType := EventType;
                        TimelineEvents.EventDateTime := SubscriptionRequest.SystemCreatedAt;
                        TimelineEvents.SourceTableId := Database::"NPR MM Subscr. Request";
                        TimelineEvents.SourceSystemId := SubscriptionRequest.SystemId;
                        TimelineEvents.EventCreatedBy := GetUserName(SubscriptionRequest.SystemCreatedBy);
                        TimelineEvents.Insert();
                    end;
                until SubscriptionRequest.Next() = 0;
        until Subscription.Next() = 0;
    end;

    local procedure GetSubscriptionEventType(RequestType: Enum "NPR MM Subscr. Request Type"; var EventType: Enum "NPR MMTimelineEventType"): Boolean
    begin
        case RequestType of
            RequestType::"Initial Sale":
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_INITIAL_SALE;
            RequestType::Renew:
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_RENEW;
            RequestType::Regret:
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_REGRET;
            RequestType::"Partial Regret":
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_PARTIAL_REGRET;
            RequestType::"Payment Method Collection",
            RequestType::"Payment Method Change":
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_PAYMENT_METHOD;
            RequestType::Terminate:
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_TERMINATE;
            RequestType::Enable:
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_ENABLE;
            RequestType::Disable:
                EventType := "NPR MMTimelineEventType"::SUBSCRIPTION_DISABLE;
            else
                exit(false);
        end;
        exit(true);
    end;

    local procedure CollectedMemberInfoChangeEvents(MembershipEntryNo: Integer; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        MembershipRole: Record "NPR MM Membership Role";
        MemberEntryNoFilter: TextBuilder;
    begin
        MembershipRole.SetLoadFields("Member Entry No.");
        MembershipRole.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        if not MembershipRole.FindSet() then
            exit;
        repeat
            if (MemberEntryNoFilter.Length() > 0) then
                MemberEntryNoFilter.Append('|');
            MemberEntryNoFilter.Append(Format(MembershipRole."Member Entry No."));
        until MembershipRole.Next() = 0;

        AddMemberChangeEvents(MemberEntryNoFilter.ToText(), TimelineEvents);
    end;

    local procedure AddMemberChangeEvents(MemberEntryNoFilter: Text; var TimelineEvents: Record "NPR MMTimelineEventBuffer")
    var
        MemberChangeLog: Record "NPR MM Member Change Log";
    begin
        if (MemberEntryNoFilter = '') then
            exit;

        MemberChangeLog.SetCurrentKey("Member Entry No.");
        MemberChangeLog.SetFilter("Member Entry No.", MemberEntryNoFilter);
        if not MemberChangeLog.FindSet() then
            exit;
        repeat
            TimelineEvents.EntryNo := TimelineEvents.EntryNo + 1;
            TimelineEvents.EventType := "NPR MMTimelineEventType"::MEMBER_INFO_CHANGED;
            TimelineEvents.EventDateTime := MemberChangeLog.SystemCreatedAt;
            TimelineEvents.SourceTableId := Database::"NPR MM Member Change Log";
            TimelineEvents.SourceSystemId := MemberChangeLog.SystemId;
            TimelineEvents.EventCreatedBy := GetUserName(MemberChangeLog.SystemCreatedBy);
            TimelineEvents.Insert();
        until MemberChangeLog.Next() = 0;
    end;

}