page 6151036 "NPR MM Membership Timeline"
{
    Extensible = false;
    Caption = 'Membership Timeline';
    PageType = Card;
    UsageCategory = None;
    ApplicationArea = NPRMembershipEssential, NPRMembershipAdvanced;

    layout
    {
        area(content)
        {
            usercontrol(Timeline; "NPR MMMembershipTimeline")
            {
                ApplicationArea = NPRMembershipEssential, NPRMembershipAdvanced;

                trigger OnControlReady()
                begin
                    _ControlReady := true;
                    SendContext();
                    SendTimelineData();
                end;

                trigger OnRequestData()
                begin
                    SendTimelineData();
                end;
            }
        }
    }

    internal procedure SetMembership(MembershipEntryNo: Integer)
    var
        Membership: Record "NPR MM Membership";
    begin
        Membership.Get(MembershipEntryNo);
        _MembershipEntryNo := MembershipEntryNo;
        if (_ControlReady) then
            SendTimelineData();
    end;

    local procedure SendContext()
    var
        MembershipEntry: Record "NPR MM Membership Entry";
        Json: Codeunit "NPR Json Builder";
        Month: Integer;
    begin
        Json.Initialize();
        Json.StartObject();
        Json.StartObject('captions')
            .AddProperty('newestFirst', NewestFirstLbl)
            .AddProperty('oldestFirst', OldestFirstLbl)
            .AddProperty('refresh', RefreshLbl)
            .AddProperty('search', SearchLbl)
            .AddProperty('all', AllLbl)
            .AddProperty('catMembership', CategoryMembershipLbl)
            .AddProperty('catMember', CategoryMemberLbl)
            .AddProperty('catCard', CategoryCardLbl)
            .AddProperty('catSubscription', CategorySubscriptionLbl)
            .AddProperty('catChange', CategoryChangeLbl)
            .AddProperty('catOther', CategoryOtherLbl)
            .AddProperty('activeUntil', ActiveUntilLbl)
            .AddProperty('startsOn', StartsOnLbl)
            .AddProperty('expiredOn', ExpiredOnLbl)
            .AddProperty('awaitingFirstUse', AwaitingFirstUseLbl)
            .AddProperty('blocked', BlockedLbl)
            .AddProperty('noPeriod', NoPeriodLbl)
            .AddProperty('today', TodayLbl)
            .AddProperty('by', ByLbl)
            .AddProperty('events', EventCountLbl)
            .AddProperty('noEvents', NoEventsLbl)
            .AddProperty('clearFilters', ClearFiltersLbl)
            .AddProperty('fieldsChanged', FieldsChangedLbl)
            .AddProperty('changed', BinaryChangedLbl)
            .AddProperty('emptyValue', EmptyValueLbl)
            .AddProperty('valid', ValidLbl)
            .AddProperty('plannedUntil', PlannedUntilLbl)
            .AddProperty('regretted', RegrettedLbl)
            .AddProperty('cancelled', CancelledLbl)
            .AddProperty('replaced', ReplacedLbl)
            .AddProperty('replacedBy', ReplacedByLbl)
            .AddProperty('status', StatusLbl)
            .AddProperty('created', CreatedLbl)
            .AddProperty('eventsInPeriod', EventsInPeriodLbl)
            .AddProperty('member', MemberLbl)
            .AddProperty('card', CardLbl)
            .AddProperty('details', DetailsLbl)
            .AddProperty('noDate', NoDateLbl)
            .AddProperty('close', CloseLbl)
            .AddProperty('cancelledPeriod', CancelledPeriodLbl)
            .AddProperty('refund', RefundLbl)
            .AddProperty('membershipEntry', MembershipEntryHeadingLbl)
            .AddProperty('entryNo', MembershipEntry.FieldCaption("Entry No."))
            .AddProperty('membershipCode', MembershipEntry.FieldCaption("Membership Code"))
            .AddProperty('itemNo', MembershipEntry.FieldCaption("Item No."))
            .AddProperty('amountInclVat', MembershipEntry.FieldCaption("Amount Incl VAT"))
            .AddProperty('receiptNo', MembershipEntry.FieldCaption("Receipt No."))
            .AddProperty('documentNo', MembershipEntry.FieldCaption("Document No."));
        Json.EndObject();
        // The ribbon labels months without events, so it needs every month name.
        Json.StartArray('monthsShort');
        for Month := 1 to 12 do
            Json.AddValue(Format(DMY2Date(1, Month, 2000), 0, '<Month Text,3>'));
        Json.EndArray();
        Json.EndObject();
        CurrPage.Timeline.SetContext(Json.BuildAsText());
    end;

    local procedure SendTimelineData()
    var
        Membership: Record "NPR MM Membership";
        MembershipSetup: Record "NPR MM Membership Setup";
        TempTimelineEvents: Record "NPR MMTimelineEventBuffer" temporary;
        TimelineHandler: Codeunit "NPR MMTimelineHandler";
        Json: Codeunit "NPR Json Builder";
        MemberEntryNoBySystemId: Dictionary of [Guid, Integer];
        DateTexts: Dictionary of [Text, Text];
        BlockReasonText: Text;
    begin
        if (not _ControlReady) then
            exit;
        if (not Membership.Get(_MembershipEntryNo)) then
            exit;

        CurrPage.Caption(StrSubstNo(PageCaptionLbl, Membership."External Membership No."));

        if (not MembershipSetup.Get(Membership."Membership Code")) then
            MembershipSetup.Init();

        if (Membership.Blocked and (Membership."Block Reason" <> Membership."Block Reason"::UNKNOWN)) then
            BlockReasonText := Format(Membership."Block Reason");

        // Same collector as the classic list, so PTE event types show here too.
        TimelineHandler.GetTimelineEvents(Membership."Entry No.", TempTimelineEvents);

        Json.Initialize();
        Json.StartObject()
            .AddProperty('today', Today());
        AddDateText(Today(), DateTexts);

        Json.StartObject('membership')
            .AddProperty('entryNo', Membership."Entry No.")
            .AddProperty('externalNo', Membership."External Membership No.")
            .AddProperty('membershipCode', Membership."Membership Code")
            .AddProperty('membershipDescription', MembershipSetup.Description)
            .AddProperty('customerNo', Membership."Customer No.")
            .AddProperty('blocked', Membership.Blocked)
            .AddProperty('blockReasonText', BlockReasonText);
        Json.EndObject();

        EmitMembers(Membership."Entry No.", Json, MemberEntryNoBySystemId);
        EmitPeriods(Membership."Entry No.", Json, DateTexts);
        EmitEvents(TempTimelineEvents, MemberEntryNoBySystemId, Json, DateTexts);
        EmitDateTexts(DateTexts, Json);

        Json.EndObject();
        CurrPage.Timeline.SetTimelineData(Json.BuildAsText());
    end;

    local procedure EmitMembers(MembershipEntryNo: Integer; var Json: Codeunit "NPR Json Builder"; var MemberEntryNoBySystemId: Dictionary of [Guid, Integer])
    var
        MembershipRole: Record "NPR MM Membership Role";
        Member: Record "NPR MM Member";
    begin
        Json.StartArray('members');
        MembershipRole.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        if (MembershipRole.FindSet()) then
            repeat
                if (Member.Get(MembershipRole."Member Entry No.")) then
                    if (not MemberEntryNoBySystemId.ContainsKey(Member.SystemId)) then begin
                        MemberEntryNoBySystemId.Add(Member.SystemId, Member."Entry No.");
                        Json.StartObject()
                            .AddProperty('entryNo', Member."Entry No.")
                            .AddProperty('externalNo', Member."External Member No.")
                            .AddProperty('displayName', Member."Display Name")
                            .AddProperty('roleText', Format(MembershipRole."Member Role"))
                            .AddProperty('blocked', (Member.Blocked or MembershipRole.Blocked));
                        Json.EndObject();
                    end;
            until (MembershipRole.Next() = 0);
        Json.EndArray();
    end;

    local procedure EmitPeriods(MembershipEntryNo: Integer; var Json: Codeunit "NPR Json Builder"; var DateTexts: Dictionary of [Text, Text])
    var
        MembershipEntry: Record "NPR MM Membership Entry";
        TimelineDescribeEvent: Codeunit "NPR MMTimelineDescribeEvent";
        PlannedUntil: Date;
        SoldUntil: Date;
        ContextOrdinal: Integer;
        OriginalContextOrdinal: Integer;
    begin
        Json.StartArray('periods');
        MembershipEntry.SetCurrentKey("Membership Entry No.");
        MembershipEntry.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        if (MembershipEntry.FindSet()) then
            repeat
                PlannedUntil := MembershipEntry."Valid Until Date";
                if (MembershipEntry.Cancelled or (MembershipEntry."Closed By Entry No." <> 0)) then begin
                    SoldUntil := TimelineDescribeEvent.SoldUntilDate(MembershipEntry);
                    if (SoldUntil > PlannedUntil) then
                        PlannedUntil := SoldUntil;
                end;

                ContextOrdinal := MembershipEntry.Context;
                OriginalContextOrdinal := MembershipEntry."Original Context";
                AddDateText(MembershipEntry."Valid From Date", DateTexts);
                AddDateText(MembershipEntry."Valid Until Date", DateTexts);
                AddDateText(PlannedUntil, DateTexts);
                AddDateText(DT2Date(MembershipEntry.CancelledAt), DateTexts);

                Json.StartObject()
                    .AddProperty('id', FormatId(MembershipEntry.SystemId))
                    .AddProperty('entryNo', MembershipEntry."Entry No.")
                    .AddProperty('context', ContextOrdinal)
                    .AddProperty('contextText', Format(MembershipEntry.Context))
                    .AddProperty('originalContext', OriginalContextOrdinal)
                    .AddProperty('originalContextText', Format(MembershipEntry."Original Context"))
                    .AddProperty('validFrom', MembershipEntry."Valid From Date")
                    .AddProperty('validUntil', MembershipEntry."Valid Until Date")
                    .AddProperty('plannedUntil', PlannedUntil)
                    .AddProperty('activateOnFirstUse', MembershipEntry."Activate On First Use")
                    .AddProperty('blocked', MembershipEntry.Blocked)
                    .AddProperty('cancelled', MembershipEntry.Cancelled)
                    .AddProperty('cancelledDate', DT2Date(MembershipEntry.CancelledAt))
                    .AddProperty('closedByEntryNo', MembershipEntry."Closed By Entry No.")
                    .AddProperty('membershipCode', MembershipEntry."Membership Code")
                    .AddProperty('itemNo', MembershipEntry."Item No.")
                    .AddProperty('description', MembershipEntry.Description)
                    .AddProperty('amountText', TimelineDescribeEvent.FormatAmount(MembershipEntry."Amount Incl VAT"))
                    .AddProperty('receiptNo', MembershipEntry."Receipt No.")
                    .AddProperty('documentNo', MembershipEntry."Document No.")
                    .AddProperty('createdText', TimelineDescribeEvent.FormatDateTime(TimelineDescribeEvent.EntryCreatedAt(MembershipEntry)));
                EmitCancels(MembershipEntry, Json, DateTexts);
                Json.EndObject();
            until (MembershipEntry.Next() = 0);
        Json.EndArray();
    end;

    // Each cancel writes its link before it cuts, so the links divide the cut-off tail into one piece per cancel.
    local procedure EmitCancels(MembershipEntry: Record "NPR MM Membership Entry"; var Json: Codeunit "NPR Json Builder"; var DateTexts: Dictionary of [Text, Text])
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        CancelledFrom: Date;
        CancelledOn: Date;
    begin
        Json.StartArray('cancels');
        if (MembershipEntry.Cancelled) then begin
            MembershipEntryLink.SetCurrentKey("Membership Entry No.", Context);
            MembershipEntryLink.SetFilter("Membership Entry No.", '=%1', MembershipEntry."Entry No.");
            MembershipEntryLink.SetFilter(Context, '=%1', MembershipEntryLink.Context::CANCEL);
            MembershipEntryLink.SetFilter("Context Period Starting Date", '<>%1', 0D);
            MembershipEntryLink.SetFilter("Context Period Ending Date", '<>%1', 0D);
            MembershipEntryLink.SetLoadFields("Context Period Starting Date", "Context Period Ending Date");
            if (MembershipEntryLink.FindSet()) then
                repeat
                    CancelledFrom := CalcDate('<+1D>', MembershipEntryLink."Context Period Starting Date");
                    CancelledOn := DT2Date(MembershipEntryLink.SystemCreatedAt);
                    AddDateText(CancelledFrom, DateTexts);
                    AddDateText(MembershipEntryLink."Context Period Ending Date", DateTexts);
                    AddDateText(CancelledOn, DateTexts);

                    Json.StartObject()
                        .AddProperty('from', CancelledFrom)
                        .AddProperty('until', MembershipEntryLink."Context Period Ending Date")
                        .AddProperty('cancelledOn', CancelledOn);
                    Json.EndObject();
                until (MembershipEntryLink.Next() = 0);
        end;
        Json.EndArray();
    end;

    local procedure EmitEvents(var TimelineEvents: Record "NPR MMTimelineEventBuffer"; MemberEntryNoBySystemId: Dictionary of [Guid, Integer]; var Json: Codeunit "NPR Json Builder"; var DateTexts: Dictionary of [Text, Text])
    var
        MemberCard: Record "NPR MM Member Card";
        MemberChangeLog: Record "NPR MM Member Change Log";
        MediaLink: Record "NPR CloudflareMediaLink";
        MembershipEntry: Record "NPR MM Membership Entry";
        TimelineDescribeEvent: Codeunit "NPR MMTimelineDescribeEvent";
        Category: Text;
        PeriodId: Text;
        CardNo: Text;
        MemberEntryNo: Integer;
        HasChange: Boolean;
        HasMembershipEntry: Boolean;
    begin
        Json.StartArray('events');
        TimelineEvents.Reset();
        TimelineEvents.SetFilter(HideEvent, '=%1', false);
        if (TimelineEvents.FindSet()) then
            repeat
                Category := 'other';
                PeriodId := '';
                CardNo := '';
                MemberEntryNo := 0;
                HasChange := false;
                HasMembershipEntry := false;

                // Category by source table, so new event types need no mapping. Unknown tables (PTEs) fall to "other".
                case TimelineEvents.SourceTableId of
                    Database::"NPR MM Membership":
                        Category := 'membership';
                    Database::"NPR MM Membership Entry":
                        begin
                            Category := 'membership';
                            PeriodId := FormatId(TimelineEvents.SourceSystemId);
                            HasMembershipEntry := MembershipEntry.GetBySystemId(TimelineEvents.SourceSystemId);
                        end;
                    Database::"NPR MM Member":
                        begin
                            Category := 'member';
                            if (not MemberEntryNoBySystemId.Get(TimelineEvents.SourceSystemId, MemberEntryNo)) then
                                MemberEntryNo := 0;
                        end;
                    Database::"NPR CloudflareMediaLink":
                        begin
                            Category := 'member';
                            if (MediaLink.GetBySystemId(TimelineEvents.SourceSystemId)) then
                                if (not MemberEntryNoBySystemId.Get(MediaLink."RecordId", MemberEntryNo)) then
                                    MemberEntryNo := 0;
                        end;
                    Database::"NPR MM Member Card":
                        begin
                            Category := 'card';
                            if (MemberCard.GetBySystemId(TimelineEvents.SourceSystemId)) then begin
                                MemberEntryNo := MemberCard."Member Entry No.";
                                CardNo := MemberCard."External Card No.";
                            end;
                        end;
                    Database::"NPR MM Subscr. Request":
                        Category := 'subscription';
                    Database::"NPR MM Member Change Log":
                        begin
                            Category := 'change';
                            if (MemberChangeLog.GetBySystemId(TimelineEvents.SourceSystemId)) then begin
                                MemberEntryNo := MemberChangeLog."Member Entry No.";
                                HasChange := true;
                            end;
                        end;
                end;

                Json.StartObject()
                    .AddProperty('id', TimelineEvents.EntryNo)
                    .AddProperty('type', TimelineEvents.EventType.AsInteger())
                    .AddProperty('typeText', Format(TimelineEvents.EventType))
                    .AddProperty('category', Category)
                    .AddProperty('title', TimelineEvents.Title)
                    .AddProperty('details', TimelineEvents.Details)
                    .AddProperty('at', TimelineEvents.EventDateTime)
                    .AddProperty('date', DT2Date(TimelineEvents.EventDateTime))
                    .AddProperty('createdBy', TimelineEvents.EventCreatedBy)
                    .AddProperty('periodId', PeriodId)
                    .AddProperty('memberEntryNo', MemberEntryNo)
                    .AddProperty('cardNo', CardNo);
                if (TimelineEvents.EventDateTime <> 0DT) then begin
                    AddDateText(DT2Date(TimelineEvents.EventDateTime), DateTexts);
                    Json.AddProperty('atText', TimelineDescribeEvent.FormatDateTime(TimelineEvents.EventDateTime))
                        .AddProperty('timeText', TimelineDescribeEvent.FormatTimeOfDay(TimelineEvents.EventDateTime))
                        .AddProperty('weekdayText', Format(DT2Date(TimelineEvents.EventDateTime), 0, '<Weekday Text,3>'))
                        .AddProperty('monthText', Format(DT2Date(TimelineEvents.EventDateTime), 0, '<Month Text> <Year4>'));
                end;
                if (HasChange) then
                    EmitChange(MemberChangeLog, Json);
                if (HasMembershipEntry) then
                    EmitMembershipEntryEventFacts(TimelineEvents.EventType, MembershipEntry, Json, DateTexts);
                Json.EndObject();
            until (TimelineEvents.Next() = 0);
        Json.EndArray();
    end;

    local procedure EmitChange(MemberChangeLog: Record "NPR MM Member Change Log"; var Json: Codeunit "NPR Json Builder")
    var
        FieldRec: Record Field;
        FieldCaptionText: Text;
        IsBinary: Boolean;
    begin
        FieldCaptionText := Format(MemberChangeLog."Field No.");
        if (FieldRec.Get(Database::"NPR MM Member", MemberChangeLog."Field No.")) then begin
            FieldCaptionText := FieldRec."Field Caption";
            IsBinary := FieldRec.Type in [FieldRec.Type::Media, FieldRec.Type::MediaSet, FieldRec.Type::BLOB];
        end;

        Json.StartObject('change')
            .AddProperty('field', FieldCaptionText)
            .AddProperty('binary', IsBinary);
        if (not IsBinary) then
            Json.AddProperty('oldValue', MemberChangeLog."Old Value")
                .AddProperty('newValue', MemberChangeLog."New Value");
        Json.EndObject();
    end;

    // A cancel or regret changes an existing entry, so the event carries its own facts: the cut tail and the refund.
    local procedure EmitMembershipEntryEventFacts(EventType: Enum "NPR MMTimelineEventType"; MembershipEntry: Record "NPR MM Membership Entry"; var Json: Codeunit "NPR Json Builder"; var DateTexts: Dictionary of [Text, Text])
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        TimelineDescribeEvent: Codeunit "NPR MMTimelineDescribeEvent";
        CancelledFrom: Date;
        CancelledUntil: Date;
        CancelAmount: Decimal;
        RegretAmount: Decimal;
    begin
        case EventType of
            "NPR MMTimelineEventType"::MEMBERSHIP_CANCEL:
                begin
                    Json.AddProperty('kind', 'cancel');
                    TimelineDescribeEvent.IsCancelled(MembershipEntry, CancelledFrom, CancelledUntil);
                    if (CancelledUntil <> 0D) then begin
                        Json.AddProperty('cancelledFrom', CancelledFrom)
                            .AddProperty('cancelledUntil', CancelledUntil);
                        AddDateText(CancelledFrom, DateTexts);
                        AddDateText(CancelledUntil, DateTexts);
                    end;
                    if (MembershipEntryLink.FindAmountInclVat(MembershipEntry."Entry No.", MembershipEntryLink.Context::CANCEL, CancelAmount)) then
                        Json.AddProperty('refundAmountText', TimelineDescribeEvent.FormatAmount(CancelAmount));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_REGRET:
                begin
                    Json.AddProperty('kind', 'regret');
                    if (TimelineDescribeEvent.FindRegretAmountInclVat(MembershipEntry, RegretAmount)) then
                        Json.AddProperty('refundAmountText', TimelineDescribeEvent.FormatAmount(RegretAmount));
                end;
        end;
    end;

    // The add-in shows dates as BC formats them, looked up by the ISO date in the payload.
    local procedure AddDateText(DateValue: Date; var DateTexts: Dictionary of [Text, Text])
    var
        TimelineDescribeEvent: Codeunit "NPR MMTimelineDescribeEvent";
        IsoDate: Text;
    begin
        if (DateValue = 0D) then
            exit;
        IsoDate := Format(DateValue, 0, 9);
        if (not DateTexts.ContainsKey(IsoDate)) then
            DateTexts.Add(IsoDate, TimelineDescribeEvent.FormatDate(DateValue));
    end;

    local procedure EmitDateTexts(DateTexts: Dictionary of [Text, Text]; var Json: Codeunit "NPR Json Builder")
    var
        IsoDate: Text;
    begin
        Json.StartObject('dateText');
        foreach IsoDate in DateTexts.Keys() do
            Json.AddProperty(IsoDate, DateTexts.Get(IsoDate));
        Json.EndObject();
    end;


    local procedure FormatId(Id: Guid): Text
    begin
        exit(Format(Id, 0, 4).ToLower());
    end;

    var
        _MembershipEntryNo: Integer;
        _ControlReady: Boolean;
        PageCaptionLbl: Label 'Membership Timeline - %1', Comment = '%1 = External Membership No.';
        NewestFirstLbl: Label 'Newest first';
        OldestFirstLbl: Label 'Oldest first';
        RefreshLbl: Label 'Refresh';
        SearchLbl: Label 'Search events...';
        AllLbl: Label 'All';
        CategoryMembershipLbl: Label 'Membership events', Comment = 'Filter chip for events about the membership itself: issued, activated, renewed, cancelled. The number of events follows in a separate badge.';
        CategoryMemberLbl: Label 'Member events', Comment = 'Filter chip for events about the members: added, blocked, image. The number of events follows in a separate badge.';
        CategoryCardLbl: Label 'Card events', Comment = 'Filter chip for member card events. The number of events follows in a separate badge.';
        CategorySubscriptionLbl: Label 'Subscription events', Comment = 'Filter chip for subscription request events. The number of events follows in a separate badge.';
        CategoryChangeLbl: Label 'Member info changes', Comment = 'Filter chip for field-level changes to member information. The number of changes follows in a separate badge.';
        CategoryOtherLbl: Label 'Other events', Comment = 'Filter chip for event types added by extensions. The number of events follows in a separate badge.';
        ActiveUntilLbl: Label 'Active until %1', Comment = '%1 = date the current, uninterrupted membership period ends';
        StartsOnLbl: Label 'Starts %1', Comment = '%1 = date the first future membership period starts';
        ExpiredOnLbl: Label 'Expired %1', Comment = '%1 = date the last membership period ended';
        AwaitingFirstUseLbl: Label 'Awaiting first use';
        BlockedLbl: Label 'Blocked';
        NoPeriodLbl: Label 'No membership period';
        TodayLbl: Label 'Today';
        ByLbl: Label 'by %1', Comment = '%1 = name of the user who caused the event';
        EventCountLbl: Label '%1 events', Comment = '%1 = number of events shown';
        NoEventsLbl: Label 'No events match the filter.';
        ClearFiltersLbl: Label 'Clear filters';
        FieldsChangedLbl: Label '%1 fields changed', Comment = '%1 = number of member fields changed in one edit';
        BinaryChangedLbl: Label 'changed', Comment = 'Shown instead of old and new value for a changed picture or other binary field.';
        EmptyValueLbl: Label '(empty)';
        ValidLbl: Label 'Valid';
        PlannedUntilLbl: Label 'Planned until', Comment = 'The end date the period had when it was sold, before a cancel or alteration moved it.';
        RegrettedLbl: Label 'Regretted';
        CancelledLbl: Label 'Cancelled';
        ReplacedLbl: Label 'Replaced', Comment = 'The period was ended early by an upgrade or extension.';
        ReplacedByLbl: Label 'Replaced by entry %1', Comment = '%1 = Entry No. of the membership entry that ended this one';
        StatusLbl: Label 'Status';
        CreatedLbl: Label 'Created';
        EventsInPeriodLbl: Label 'Events in this period';
        MemberLbl: Label 'Member';
        CardLbl: Label 'Card';
        DetailsLbl: Label 'Details';
        NoDateLbl: Label 'No date';
        CloseLbl: Label 'Close';
        CancelledPeriodLbl: Label 'Cancelled period', Comment = 'The part of a membership period that a cancel, upgrade or extension cut off.';
        RefundLbl: Label 'Refund', Comment = 'The amount paid back when a membership was regretted or cancelled, incl. VAT. Usually shown as a negative amount.';
        MembershipEntryHeadingLbl: Label 'Membership entry %1', Comment = '%1 = Entry No. of the membership entry the event belongs to';
}
