codeunit 6151091 "NPR MMTimelineDescribeEvent" implements "NPR MMTimelineTypeInterface"
{
    Access = Internal;
    procedure CollectEvents(MembershipEntryNo: Integer; var TimelineEvent: Record "NPR MMTimelineEventBuffer"; var InsertEvents: Boolean)
    begin
        // The core events are collected directly in the timeline handler. 
        // This method is for non-core events.
        InsertEvents := false;
    end;

    procedure DescribeEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    begin
        case TimelineEvent.EventType of
            "NPR MMTimelineEventType"::MEMBERSHIP_ISSUED,
            "NPR MMTimelineEventType"::MEMBERSHIP_ACTIVATED,
            "NPR MMTimelineEventType"::MEMBERSHIP_RENEWED,
            "NPR MMTimelineEventType"::MEMBERSHIP_REGRET,
            "NPR MMTimelineEventType"::MEMBERSHIP_UPGRADE,
            "NPR MMTimelineEventType"::MEMBERSHIP_EXTEND,
            "NPR MMTimelineEventType"::MEMBERSHIP_CANCEL,
            "NPR MMTimelineEventType"::MEMBERSHIP_AUTORENEW,
            "NPR MMTimelineEventType"::MEMBERSHIP_FOREIGN:
                DescribeMembershipEvent(TimelineEvent);

            "NPR MMTimelineEventType"::MEMBER_ADDED,
            "NPR MMTimelineEventType"::MEMBER_LAST_BLOCKED,
            "NPR MMTimelineEventType"::MEMBER_LAST_UPDATED:
                DescribeMemberEvent(TimelineEvent);

            "NPR MMTimelineEventType"::MEMBER_IMAGE_ADDED,
            "NPR MMTimelineEventType"::MEMBER_IMAGE_LAST_UPDATED:
                DescribeMemberImageEvent(TimelineEvent);

            "NPR MMTimelineEventType"::MEMBER_CARD_ADDED:
                DescribeMemberCardEvent(TimelineEvent);

            "NPR MMTimelineEventType"::SUBSCRIPTION_INITIAL_SALE,
            "NPR MMTimelineEventType"::SUBSCRIPTION_RENEW,
            "NPR MMTimelineEventType"::SUBSCRIPTION_REGRET,
            "NPR MMTimelineEventType"::SUBSCRIPTION_PARTIAL_REGRET,
            "NPR MMTimelineEventType"::SUBSCRIPTION_PAYMENT_METHOD,
            "NPR MMTimelineEventType"::SUBSCRIPTION_TERMINATE,
            "NPR MMTimelineEventType"::SUBSCRIPTION_ENABLE,
            "NPR MMTimelineEventType"::SUBSCRIPTION_DISABLE:
                DescribeSubscriptionEvent(TimelineEvent);

            "NPR MMTimelineEventType"::MEMBER_INFO_CHANGED:
                DescribeMemberInfoChangeEvent(TimelineEvent);
        end;

    end;


    local procedure DescribeMembershipEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    var
        CreatedLabel: Label 'Issued';
        RenewedLabel: Label 'Renewed';
        ActivatedLabel: Label 'Activated';
        RegretLabel: Label 'Regretted';
        UpgradeLabel: Label 'Upgraded';
        ExtendLabel: Label 'Extended';
        CancelLabel: Label 'Cancelled';
        AutoRenewLabel: Label 'Auto-Renewed';
        ForeignLabel: Label 'Foreign Membership';
        ActivatedDetailsLabel: Label 'The membership entry was issued on %1. The valid from date is %2 until %3. Amount %4.', Comment = '%1 = date and time the membership entry was created, %2 = valid from, %3 = valid until, %4 = amount incl. VAT';
        FirstUseDetailsLabel: Label 'The membership was issued on %1 and becomes valid on its first use. Amount %2.', Comment = '%1 = date and time the membership was issued, %2 = amount incl. VAT';
        ActivatedNoPeriodDetailsLabel: Label 'The membership entry was issued on %1. Amount %2.', Comment = '%1 = date and time the membership entry was created, %2 = amount incl. VAT';
        CreatedDetailsLabel: Label 'The membership was issued on %1.', Comment = '%1 = date and time the membership was issued';
        RenewedDetailsLabel: Label 'The membership was renewed on %1. The new valid from date is %2 until %3. Amount %4.', Comment = '%1 = date, %2 = valid from, %3 = valid until, %4 = amount incl. VAT';
        UpgradeDetailsLabel: Label 'The membership was upgraded on %1. The valid from date was %2 until %3. Amount %4.', Comment = '%1 = date, %2 = valid from, %3 = valid until, %4 = amount incl. VAT';
        ExtendDetailsLabel: Label 'The membership was extended on %1. The valid from date was %2 until %3. Amount %4.', Comment = '%1 = date, %2 = valid from, %3 = valid until, %4 = amount incl. VAT';
        UpgradeReplacesDetailsLabel: Label 'The membership was upgraded from %2 to %3 on %1. From %4, %3 replaces %2 and is valid until %5. Amount %6.', Comment = '%1 = date and time of the upgrade, %2 = membership code before the upgrade, %3 = membership code after the upgrade, %4 = first day of the upgraded period, %5 = last day of the upgraded period, %6 = amount incl. VAT';
        ExtendReplacesDetailsLabel: Label 'The membership was extended on %1. From %2, the extension replaces the rest of the earlier period and is valid until %3. Amount %4.', Comment = '%1 = date and time of the extension, %2 = first day of the extension, %3 = last day of the extension, %4 = amount incl. VAT';
        AutoRenewDetailsLabel: Label 'The membership was auto-renewed on %1. The valid from date was %2 until %3. Amount %4.', Comment = '%1 = date, %2 = valid from, %3 = valid until, %4 = amount incl. VAT';
        ForeignDetailsLabel: Label 'The membership was marked as foreign membership on %1. The valid from date was %2 until %3.';

        CancelDetailsLabel: Label 'The membership was cancelled on %1. New valid until date is %2.', Comment = '%1 = date and time of the cancel, %2 = new valid until date';
        CancelRefundLabel: Label 'Refund %1.', Comment = '%1 = amount incl. VAT on the POS sale line that made the cancel, usually negative. Appended as its own sentence to the cancel text.';
        CancelledPeriodDetailsLabel: Label 'The membership was cancelled on %1. The period from %2 until %3 is cancelled.', Comment = '%1 = date and time of the cancel, %2 = first cancelled date, %3 = last cancelled date (the end the period was sold with)';
        RegretDetailsLabel: Label 'The membership was regretted on %1. Refund %2.', Comment = '%1 = date and time of the regret, %2 = refunded amount incl. VAT (negative)';
        RegretNoAmountDetailsLabel: Label 'The membership was regretted on %1.', Comment = '%1 = date and time of the regret';

        MembershipEntry: Record "NPR MM Membership Entry";
        ReplacedEntry: Record "NPR MM Membership Entry";
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        CancelledFrom: Date;
        CancelledUntil: Date;
        CancelAmount: Decimal;
        RegretAmount: Decimal;
    begin
        case TimelineEvent.EventType of
            "NPR MMTimelineEventType"::MEMBERSHIP_ISSUED:
                begin
                    TimelineEvent.Title := CreatedLabel;
                    // The handler points the issue at an entry that waits for its first use.
                    if (TimelineEvent.SourceTableId = Database::"NPR MM Membership Entry") then begin
                        MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                        TimelineEvent.Details := StrSubstNo(FirstUseDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatAmount(MembershipEntry."Amount Incl VAT"));
                    end else
                        TimelineEvent.Details := StrSubstNo(CreatedDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_ACTIVATED:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := ActivatedLabel;
                    // An entry without dates waits for its first use, or has bad data.
                    if (MembershipEntry."Valid From Date" <> 0D) then
                        TimelineEvent.Details := StrSubstNo(ActivatedDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"))
                    else
                        if (MembershipEntry."Activate On First Use") then
                            TimelineEvent.Details := StrSubstNo(FirstUseDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatAmount(MembershipEntry."Amount Incl VAT"))
                        else
                            TimelineEvent.Details := StrSubstNo(ActivatedNoPeriodDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatAmount(MembershipEntry."Amount Incl VAT"));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_RENEWED:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := RenewedLabel;
                    TimelineEvent.Details := StrSubstNo(RenewedDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_UPGRADE:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := UpgradeLabel;
                    if (FindReplacedEntry(MembershipEntry, ReplacedEntry)) then
                        TimelineEvent.Details := StrSubstNo(UpgradeReplacesDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), ReplacedEntry."Membership Code", MembershipEntry."Membership Code", FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"))
                    else
                        TimelineEvent.Details := StrSubstNo(UpgradeDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_EXTEND:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := ExtendLabel;
                    if (FindReplacedEntry(MembershipEntry, ReplacedEntry)) then
                        TimelineEvent.Details := StrSubstNo(ExtendReplacesDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"))
                    else
                        TimelineEvent.Details := StrSubstNo(ExtendDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_AUTORENEW:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := AutoRenewLabel;
                    TimelineEvent.Details := StrSubstNo(AutoRenewDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)), FormatAmount(MembershipEntry."Amount Incl VAT"));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_FOREIGN:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := ForeignLabel;
                    TimelineEvent.Details := StrSubstNo(ForeignDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid From Date"), FormatDate(SaleEndDate(MembershipEntry)));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_REGRET:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := RegretLabel;
                    // The entry's creation time is the sale, not the regret.
                    if (FindRegretAmountInclVat(MembershipEntry, RegretAmount)) then
                        TimelineEvent.Details := StrSubstNo(RegretDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatAmount(RegretAmount))
                    else
                        TimelineEvent.Details := StrSubstNo(RegretNoAmountDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime));
                end;
            "NPR MMTimelineEventType"::MEMBERSHIP_CANCEL:
                begin
                    MembershipEntry.GetBySystemId(TimelineEvent.SourceSystemId);
                    TimelineEvent.Title := CancelLabel;
                    IsCancelled(MembershipEntry, CancelledFrom, CancelledUntil);
                    if (CancelledUntil <> 0D) then
                        TimelineEvent.Details := StrSubstNo(CancelledPeriodDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(CancelledFrom), FormatDate(CancelledUntil))
                    else
                        TimelineEvent.Details := StrSubstNo(CancelDetailsLabel, FormatDateTime(TimelineEvent.EventDateTime), FormatDate(MembershipEntry."Valid Until Date"));
                    if (MembershipEntryLink.FindAmountInclVat(MembershipEntry."Entry No.", MembershipEntryLink.Context::CANCEL, CancelAmount)) then
                        TimelineEvent.Details := CopyStr(TimelineEvent.Details + ' ' + StrSubstNo(CancelRefundLabel, FormatAmount(CancelAmount)), 1, MaxStrLen(TimelineEvent.Details));
                end;

        end;
    end;

    local procedure DescribeMemberEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    var
        AddedLabel: Label 'Added Member';
        BlockedLabel: Label 'Blocked Member';
        UpdatedLabel: Label 'Updated Member';
        AddedDescription: Label 'The member %1 was added on %2.';
        BlockedDescription: Label 'The member %1 was blocked on %2 by %3.';
        UpdatedDescription: Label 'The member %1 was last updated on %2.';
        Member: Record "NPR MM Member";
    begin
        Member.GetBySystemId(TimelineEvent.SourceSystemId);
        case TimelineEvent.EventType of
            "NPR MMTimelineEventType"::MEMBER_ADDED:
                begin
                    TimelineEvent.Title := AddedLabel;
                    TimelineEvent.Details := StrSubstNo(AddedDescription, Member."Display Name", FormatDateTime(TimelineEvent.EventDateTime));
                end;
            "NPR MMTimelineEventType"::MEMBER_LAST_BLOCKED:
                begin
                    TimelineEvent.Title := BlockedLabel;
                    TimelineEvent.Details := StrSubstNo(BlockedDescription, Member."Display Name", FormatDateTime(Member."Blocked At"), Member."Blocked By");
                end;
            "NPR MMTimelineEventType"::MEMBER_LAST_UPDATED:
                begin
                    TimelineEvent.Title := UpdatedLabel;
                    TimelineEvent.Details := StrSubstNo(UpdatedDescription, Member."Display Name", FormatDateTime(Member.SystemModifiedAt));
                end;
        end;
    end;

    local procedure DescribeMemberImageEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    var
        AddedLabel: Label 'Added Image';
        UpdatedLabel: Label 'Updated Image';
        ImageAdded: Label 'Member image was added on %1.';
        ImageUpdated: Label 'Member image was updated on %1.';
        CloudflareMedia: Record "NPR CloudflareMediaLink";
    begin
        CloudflareMedia.GetBySystemId(TimelineEvent.SourceSystemId);
        case TimelineEvent.EventType of
            "NPR MMTimelineEventType"::MEMBER_IMAGE_ADDED:
                begin
                    TimelineEvent.Title := AddedLabel;
                    TimelineEvent.Details := StrSubstNo(ImageAdded, FormatDateTime(CloudflareMedia.SystemCreatedAt));
                end;
            "NPR MMTimelineEventType"::MEMBER_IMAGE_LAST_UPDATED:
                begin
                    TimelineEvent.Title := UpdatedLabel;
                    TimelineEvent.Details := StrSubstNo(ImageUpdated, FormatDateTime(CloudflareMedia.SystemModifiedAt));
                end;
        end;
    end;

    local procedure DescribeMemberCardEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    var
        AddedLabel: Label 'Added Card';
        AddedDescription: Label 'The member card %1 was added on %2.';
        MemberCard: Record "NPR MM Member Card";
    begin
        MemberCard.GetBySystemId(TimelineEvent.SourceSystemId);
        case TimelineEvent.EventType of
            "NPR MMTimelineEventType"::MEMBER_CARD_ADDED:
                begin
                    TimelineEvent.Title := AddedLabel;
                    TimelineEvent.Details := StrSubstNo(AddedDescription, MemberCard."External Card No.", FormatDateTime(MemberCard.SystemCreatedAt));
                end;
        end;
    end;

    local procedure DescribeSubscriptionEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    var
        SubscriptionRequest: Record "NPR MM Subscr. Request";
        InitialSaleDetailsLabel: Label 'Subscription initial sale on %1. Amount %2 %3. Status: %4.', Comment = '%1 = date, %2 = amount, %3 = currency, %4 = status';
        RenewDetailsLabel: Label 'Subscription renewal on %1. New valid period %2 to %3. Amount %4 %5. Status: %6.', Comment = '%1 = date, %2 = valid from, %3 = valid until, %4 = amount, %5 = currency, %6 = status';
        RegretDetailsLabel: Label 'Subscription regret on %1. Refund: %2 %3. Status: %4.', Comment = '%1 = date, %2 = refund amount, %3 = currency, %4 = status';
        PartialRegretDetailsLabel: Label 'Subscription partial regret on %1. New valid until date %2. Refund: %3 %4. Status: %5.', Comment = '%1 = date, %2 = new valid until date, %3 = refund amount, %4 = currency, %5 = status';
        PaymentMethodDetailsLabel: Label 'Payment method change on %1. Status: %2.', Comment = '%1 = date, %2 = status';
        TerminateDetailsLabel: Label 'Subscription termination requested on %1, effective %2. Status: %3.', Comment = '%1 = date, %2 = terminate at date, %3 = status';
        EnableDetailsLabel: Label 'Subscription enabled on %1. Status: %2.', Comment = '%1 = date, %2 = status';
        DisableDetailsLabel: Label 'Subscription disabled on %1. Status: %2.', Comment = '%1 = date, %2 = status';
    begin
        SubscriptionRequest.GetBySystemId(TimelineEvent.SourceSystemId);
        TimelineEvent.Title := CopyStr(Format(TimelineEvent.EventType), 1, MaxStrLen(TimelineEvent.Title));
        case TimelineEvent.EventType of
            "NPR MMTimelineEventType"::SUBSCRIPTION_INITIAL_SALE:
                TimelineEvent.Details := StrSubstNo(InitialSaleDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), FormatAmount(SubscriptionRequest.Amount), SubscriptionRequest."Currency Code", SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_RENEW:
                TimelineEvent.Details := StrSubstNo(RenewDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), FormatDate(SubscriptionRequest."New Valid From Date"), FormatDate(SubscriptionRequest."New Valid Until Date"), FormatAmount(SubscriptionRequest.Amount), SubscriptionRequest."Currency Code", SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_REGRET:
                TimelineEvent.Details := StrSubstNo(RegretDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), FormatAmount(Abs(SubscriptionRequest.Amount)), SubscriptionRequest."Currency Code", SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_PARTIAL_REGRET:
                TimelineEvent.Details := StrSubstNo(PartialRegretDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), FormatDate(SubscriptionRequest."New Valid Until Date"), FormatAmount(Abs(SubscriptionRequest.Amount)), SubscriptionRequest."Currency Code", SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_PAYMENT_METHOD:
                TimelineEvent.Details := StrSubstNo(PaymentMethodDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_TERMINATE:
                TimelineEvent.Details := StrSubstNo(TerminateDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), FormatDate(SubscriptionRequest."Terminate At"), SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_ENABLE:
                TimelineEvent.Details := StrSubstNo(EnableDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), SubscriptionRequest.Status);
            "NPR MMTimelineEventType"::SUBSCRIPTION_DISABLE:
                TimelineEvent.Details := StrSubstNo(DisableDetailsLabel, FormatDateTime(SubscriptionRequest.SystemCreatedAt), SubscriptionRequest.Status);
        end;
    end;

    // Entries from before the platform's audit fields have a blank SystemCreatedAt.
    internal procedure EntryCreatedAt(MembershipEntry: Record "NPR MM Membership Entry"): DateTime
    begin
        if (MembershipEntry.SystemCreatedAt <> 0DT) then
            exit(MembershipEntry.SystemCreatedAt);
        exit(MembershipEntry."Created At");
    end;

    // A cancel or replacement moves Valid Until back. A cancel's link keeps the end from before the cut; otherwise the duration gives it.
    internal procedure SoldUntilDate(MembershipEntry: Record "NPR MM Membership Entry"): Date
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        CancelledFrom: Date;
        CancelledUntil: Date;
    begin
        if (MembershipEntry.Cancelled) then
            if (MembershipEntryLink.FindCancelledPeriod(MembershipEntry."Entry No.", CancelledFrom, CancelledUntil)) then
                exit(CancelledUntil);
        if ((Format(MembershipEntry."Duration Dateformula") = '') or (MembershipEntry."Valid From Date" = 0D)) then
            exit(0D);
        exit(CalcDate(MembershipEntry."Duration Dateformula", MembershipEntry."Valid From Date"));
    end;

    // The cut period stays blank when unknown, such as for a Cancelled flag set by hand.
    internal procedure IsCancelled(MembershipEntry: Record "NPR MM Membership Entry"; var CancelledFrom: Date; var CancelledUntil: Date): Boolean
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        SoldUntil: Date;
    begin
        CancelledFrom := 0D;
        CancelledUntil := 0D;

        if (MembershipEntry.Cancelled) then begin
            MembershipEntryLink.FindCancelledPeriod(MembershipEntry."Entry No.", CancelledFrom, CancelledUntil);
            exit(true);
        end;

        // Cancels from before the Cancelled flag only moved Valid Until back. A cut made by an upgrade or extend is told by the replacing entry's event.
        if ((MembershipEntry."Closed By Entry No." <> 0) or (MembershipEntry."Valid Until Date" = 0D)) then
            exit(false);
        SoldUntil := SoldUntilDate(MembershipEntry);
        if (SoldUntil <= MembershipEntry."Valid Until Date") then
            exit(false);

        CancelledFrom := CalcDate('<+1D>', MembershipEntry."Valid Until Date");
        CancelledUntil := SoldUntil;
        exit(true);
    end;

    // A sale text shows the period as sold. A later cut is told by the cancel or by the replacing entry.
    local procedure SaleEndDate(MembershipEntry: Record "NPR MM Membership Entry"): Date
    var
        SoldUntil: Date;
    begin
        SoldUntil := SoldUntilDate(MembershipEntry);
        if (SoldUntil > MembershipEntry."Valid Until Date") then
            exit(SoldUntil);
        exit(MembershipEntry."Valid Until Date");
    end;

    // The cut an upgrade or extend makes in the entry it replaces gets no cancel event, so the replacing entry tells it.
    local procedure FindReplacedEntry(MembershipEntry: Record "NPR MM Membership Entry"; var ReplacedEntry: Record "NPR MM Membership Entry"): Boolean
    begin
        ReplacedEntry.SetCurrentKey("Membership Entry No.");
        ReplacedEntry.SetFilter("Membership Entry No.", '=%1', MembershipEntry."Membership Entry No.");
        ReplacedEntry.SetFilter("Closed By Entry No.", '=%1', MembershipEntry."Entry No.");
        exit(ReplacedEntry.FindLast());
    end;

    // A regret at the POS links its own line, and the cashier can change its price. A refund by receipt links nothing, and its return line repeats the sale's amount.
    // Other regrets, such as through the API, move no money in BC.
    internal procedure FindRegretAmountInclVat(MembershipEntry: Record "NPR MM Membership Entry"; var AmountInclVat: Decimal): Boolean
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        AmountInclVat := 0;

        if (MembershipEntryLink.HasLink(MembershipEntry."Entry No.", MembershipEntryLink.Context::REGRET)) then
            exit(MembershipEntryLink.FindAmountInclVat(MembershipEntry."Entry No.", MembershipEntryLink.Context::REGRET, AmountInclVat));

        if (MembershipEntry."Receipt No." = '') then
            exit(false);
        POSEntrySalesLine.SetCurrentKey("Document No.", "Line No.");
        POSEntrySalesLine.SetFilter("Document No.", '=%1', MembershipEntry."Receipt No.");
        POSEntrySalesLine.SetFilter("Line No.", '=%1', MembershipEntry."Line No.");
        if (POSEntrySalesLine.IsEmpty()) then
            exit(false);

        AmountInclVat := -MembershipEntry."Amount Incl VAT";
        exit(true);
    end;

    internal procedure FormatAmount(Amount: Decimal): Text
    begin
        exit(Format(Amount, 0, '<Precision,2:2><Standard Format,0>'));
    end;

    // The month as text and a four-digit year read the same in every region, with no day/month order or century to guess.
    internal procedure FormatDate(DateValue: Date): Text
    begin
        if (DateValue = 0D) then
            exit('');
        exit(Format(DateValue, 0, '<Day> <Month Text,3> <Year4>'));
    end;

    internal procedure FormatDateTime(DateTimeValue: DateTime): Text
    begin
        if (DateTimeValue = 0DT) then
            exit('');
        exit(FormatDate(DT2Date(DateTimeValue)) + ' ' + FormatTimeOfDay(DateTimeValue));
    end;

    // BC has no standard time format without seconds, so the time is cut from the regional date-time text.
    internal procedure FormatTimeOfDay(DateTimeValue: DateTime): Text
    var
        DateTimeText: Text;
        DatePrefix: Text;
    begin
        DateTimeText := Format(DateTimeValue);
        DatePrefix := Format(DT2Date(DateTimeValue)) + ' ';
        if (DateTimeText.StartsWith(DatePrefix)) then
            exit(CopyStr(DateTimeText, StrLen(DatePrefix) + 1));
        exit(Format(DT2Time(DateTimeValue)));
    end;

    local procedure DescribeMemberInfoChangeEvent(var TimelineEvent: Record "NPR MMTimelineEventBuffer")
    var
        MemberChangeLog: Record "NPR MM Member Change Log";
        Member: Record "NPR MM Member";
        FieldRec: Record Field;
        TitleLabel: Label 'Member Info Changed';
        DetailsLabel: Label '%1 - %2 changed from ''%3'' to ''%4''.', Comment = '%1 = table name, %2 = field name, %3 = old value, %4 = new value';
        ChangedLabel: Label '%1 - %2 changed.', Comment = '%1 = table name, %2 = field name';
        FieldCaptionText: Text;
        FieldIsBinary: Boolean;
    begin
        if (not MemberChangeLog.GetBySystemId(TimelineEvent.SourceSystemId)) then
            exit;
        TimelineEvent.Title := TitleLabel;

        if (FieldRec.Get(Database::"NPR MM Member", MemberChangeLog."Field No.")) then begin
            FieldCaptionText := FieldRec."Field Caption";
            FieldIsBinary := FieldRec.Type in [FieldRec.Type::Media, FieldRec.Type::MediaSet, FieldRec.Type::BLOB];
        end else
            FieldCaptionText := Format(MemberChangeLog."Field No.");

        if (FieldIsBinary) then
            TimelineEvent.Details := StrSubstNo(ChangedLabel, Member.TableCaption(), FieldCaptionText)
        else
            TimelineEvent.Details := StrSubstNo(DetailsLabel, Member.TableCaption(), FieldCaptionText, MemberChangeLog."Old Value", MemberChangeLog."New Value");
    end;
}