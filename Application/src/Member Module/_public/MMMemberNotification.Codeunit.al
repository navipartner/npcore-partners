codeunit 6060136 "NPR MM Member Notification"
{

    trigger OnRun()
    var
        SponsorshipTicketMgmt: Codeunit "NPR MM Sponsorship Ticket Mgt";
    begin

        // Invoked by Task Queue when scheduled for background notifications
        HandleBatchNotifications(Today());

        SponsorshipTicketMgmt.NotifyRecipients();

    end;

    var
        NOT_IMPLEMENTED: Label '%1 %2 not implemented.';
        BAD_REFERENCE: Label 'The field reference {:%1} in the textline "%2" does correspond to a valid field number.';
        INLINE_NOTIFICATION: Label 'Sends Inline Member Notifications on End of Sales.';
        REFRESH_NOTIFICATION: Label 'Renew Memberships %#1 ';
        _NOTIFICATION_ACTION: Option IGNORE,SEND,CANCEL;

    internal procedure HandleBatchNotifications(ReferenceDate: Date)
    var
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin

        SelectLatestVersion();

        MembershipNotification.SetCurrentKey("Notification Status", "Date To Notify");
        MembershipNotification.SetFilter("Notification Status", '=%1', MembershipNotification."Notification Status"::PENDING);
        MembershipNotification.SetFilter("Date To Notify", '<=%1', ReferenceDate);
        MembershipNotification.SetFilter(Blocked, '=%1', false);

        MembershipNotification.SetFilter("Processing Method", '=%1', MembershipNotification."Processing Method"::BATCH);

        if (MembershipNotification.FindSet()) then begin
            repeat
                HandleMembershipNotification(MembershipNotification);

                Commit();

            until (MembershipNotification.Next() = 0);
        end;
    end;

    internal procedure HandleMembershipNotification(MembershipNotification: Record "NPR MM Membership Notific.")
    var
        NotificationAction: Integer;
    begin

        NotificationAction := NotificationIsValid(MembershipNotification);
        if (NotificationAction = _NOTIFICATION_ACTION::SEND) then begin
            CreateRecipients(MembershipNotification);
            NotifyRecipients(MembershipNotification);
            CreateNextNotification(MembershipNotification);
            MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PROCESSED;
        end;

        if (NotificationAction = _NOTIFICATION_ACTION::CANCEL) then
            MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::CANCELED;


        if (NotificationAction <> _NOTIFICATION_ACTION::IGNORE) then begin
            MembershipNotification."Notification Processed At" := CurrentDateTime;
            MembershipNotification."Notification Processed By User" := CopyStr(UserId, 1, MaxStrLen(MembershipNotification."Notification Processed By User"));
            MembershipNotification.Modify();
        end;

        Commit();
    end;

    internal procedure ForceHandleMembershipNotification(MembershipNotification: Record "NPR MM Membership Notific.")
    begin

        CreateRecipients(MembershipNotification);
        NotifyRecipients(MembershipNotification);
        CreateNextNotification(MembershipNotification);
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PROCESSED;

        MembershipNotification."Notification Processed At" := CurrentDateTime;
        MembershipNotification."Notification Processed By User" := CopyStr(UserId, 1, MaxStrLen(MembershipNotification."Notification Processed By User"));
        MembershipNotification.Modify();

        Commit();
    end;

    local procedure NotificationIsValid(MembershipNotification: Record "NPR MM Membership Notific."): Integer
    var
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        MembershipEntry: Record "NPR MM Membership Entry";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        Coupon: Record "NPR NpDc Coupon";
        FromDate: Date;
        UntilDate: Date;
        StartDate: Date;
    begin

        if (MembershipNotification.Blocked) then
            exit(_NOTIFICATION_ACTION::IGNORE);

        if (MembershipNotification."Notification Status" <> MembershipNotification."Notification Status"::PENDING) then
            exit(_NOTIFICATION_ACTION::IGNORE);

        if (not NotificationSetup.Get(MembershipNotification."Notification Code")) then
            exit(_NOTIFICATION_ACTION::IGNORE);

        if (NotificationSetup."Cancel Overdue Notif. (Days)" = 0) then
            NotificationSetup."Cancel Overdue Notif. (Days)" := 7; // notification older than 7 days will be cancelled unless setup sets a different value

        if (MembershipNotification."Date To Notify" + Abs(NotificationSetup."Cancel Overdue Notif. (Days)") < Today()) then
            exit(_NOTIFICATION_ACTION::CANCEL);

        case MembershipNotification."Notification Trigger" of
            MembershipNotification."Notification Trigger"::RENEWAL:
                begin
                    // Notification Date is offset from subscription ends
                    StartDate := CalcDate('<+1D>', MembershipNotification."Date To Notify" + NotificationSetup."Days Before");
                    if (StartDate < Today()) then
                        StartDate := Today();

                    if (MembershipManagement.GetMembershipValidDate(MembershipNotification."Membership Entry No.", StartDate, FromDate, UntilDate)) then
                        exit(_NOTIFICATION_ACTION::CANCEL); // membership is valid, cancel notification

                    if (FromDate > Today()) then
                        exit(_NOTIFICATION_ACTION::CANCEL); // Valid in the future, but not on startdate, cancel notification

                    exit(_NOTIFICATION_ACTION::SEND); // Send notification
                end;

            MembershipNotification."Notification Trigger"::WELCOME:
                begin
                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    // Check Membership Entry for any record before creating the notification.
                    MembershipEntry.SetFilter("Membership Entry No.", '=%1', MembershipNotification."Membership Entry No.");
                    if (MembershipEntry.IsEmpty()) then
                        exit(_NOTIFICATION_ACTION::IGNORE); // Membership Entry not created yet

                    if (MembershipManagement.GetMembershipValidDate(MembershipNotification."Membership Entry No.", StartDate, FromDate, UntilDate)) then
                        exit(_NOTIFICATION_ACTION::SEND); // valid, send notification

                    // When "Days Before" is set, send notification if within the window before membership becomes active, including activate on first use (FromDate = 0D).
                    if ((NotificationSetup."Days Before" <> 0) and ((FromDate > Today()) or (FromDate = 0D))) then
                        if ((StartDate + Abs(NotificationSetup."Days Before")) >= FromDate) then
                            exit(_NOTIFICATION_ACTION::SEND); // valid, send notification

                    if (FromDate > Today()) then
                        exit(_NOTIFICATION_ACTION::IGNORE); // wait until membership becomes active

                    if (FromDate = 0D) then // activate on first use
                        exit(_NOTIFICATION_ACTION::IGNORE); // wait until membership becomes active, not yet activated

                    exit(_NOTIFICATION_ACTION::CANCEL); // Cancel welcome notification
                end;
            MembershipNotification."Notification Trigger"::RENEWAL_SUCCESS:
                begin
                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    if (MembershipManagement.GetMembershipValidDate(MembershipNotification."Membership Entry No.", StartDate, FromDate, UntilDate)) then
                        exit(_NOTIFICATION_ACTION::SEND); // valid, send notification
                end;
            MembershipNotification."Notification Trigger"::RENEWAL_FAILURE:
                begin
                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    exit(_NOTIFICATION_ACTION::SEND); // valid, send notification
                end;
            MembershipNotification."Notification Trigger"::AUTORENEWAL_ENABLED:
                begin
                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    exit(_NOTIFICATION_ACTION::SEND); // valid, send notification
                end;
            MembershipNotification."Notification Trigger"::AUTORENEWAL_DISABLED:
                begin
                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    exit(_NOTIFICATION_ACTION::SEND); // valid, send notification
                end;
            MembershipNotification."Notification Trigger"::WALLET_CREATE,
            MembershipNotification."Notification Trigger"::WALLET_UPDATE:
                begin
                    // Check Membership Entry for any record before creating the notification.
                    MembershipEntry.SetFilter("Membership Entry No.", '=%1', MembershipNotification."Membership Entry No.");
                    if (MembershipEntry.IsEmpty()) then
                        exit(_NOTIFICATION_ACTION::IGNORE); // Membership Entry not created yet

                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    if (MembershipManagement.GetMembershipValidDate(MembershipNotification."Membership Entry No.", StartDate, FromDate, UntilDate)) then
                        exit(_NOTIFICATION_ACTION::SEND); // valid, send notification

                    exit(_NOTIFICATION_ACTION::IGNORE); // Wait for the membership to become active
                end;
            MembershipNotification."Notification Trigger"::COUPON,
            MembershipNotification."Notification Trigger"::ACHIEVEMENT:
                begin
                    if (MembershipNotification."Coupon No." <> '') then
                        if (MembershipNotification."Coupon No." <> 'USER_SELECTION') then
                            if (not Coupon.Get(MembershipNotification."Coupon No.")) then
                                exit(_NOTIFICATION_ACTION::IGNORE); // Coupon not created yet or not valid

                    if ((Coupon."Ending Date" > CreateDateTime(0D, 0T)) and (Coupon."Ending Date" < CurrentDateTime())) then
                        exit(_NOTIFICATION_ACTION::CANCEL); // Coupon has expired - cancel notification

                    exit(_NOTIFICATION_ACTION::SEND); // Send
                end;
            MembershipNotification."Notification Trigger"::PAYMENT_METHOD_COLLECTION:
                begin
                    // Notification Date is offset from subscription starts
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    exit(_NOTIFICATION_ACTION::SEND); // valid, send notification
                end;
            MembershipNotification."Notification Trigger"::TERMINATION_REQUESTED:
                begin
                    StartDate := MembershipNotification."Date To Notify";
                    if (StartDate < Today()) then
                        StartDate := Today();

                    exit(_NOTIFICATION_ACTION::SEND); // valid, send notification
                end;
        end;

        exit(_NOTIFICATION_ACTION::CANCEL);
    end;

    local procedure CreateRecipients(MembershipNotification: Record "NPR MM Membership Notific.")
    var
        MembershipRole: Record "NPR MM Membership Role";
        CreateNotification: Boolean;
        NotificationMethod: Option;
        NotificationAddress: Text[100];
        NotificationEngine: Option;
    begin
        MembershipRole.SetFilter("Membership Entry No.", '=%1', MembershipNotification."Membership Entry No.");
        MembershipRole.SetFilter(Blocked, '=%1', false);
        MembershipRole.SetFilter("Member Role", '<>%1', MembershipRole."Member Role"::ANONYMOUS);

        if (MembershipNotification."Member Entry No." <> 0) then begin
            MembershipRole.SetFilter("Member Entry No.", '=%1', MembershipNotification."Member Entry No.");
        end else begin
            if (MembershipNotification."Target Member Role" <> MembershipNotification."Target Member Role"::ALL_MEMBERS) then
                MembershipRole.SetFilter("Member Role", '=%1|=%2', MembershipRole."Member Role"::ADMIN, MembershipRole."Member Role"::GUARDIAN);
        end;

        if (MembershipRole.FindSet()) then begin
            repeat
                CreateNotification := false;

                if (MembershipNotification."Notification Trigger" = MembershipNotification."Notification Trigger"::WALLET_UPDATE) then begin
                    // These types do not notify the member, only server is updated
                    CreateNotification := SetWalletNotificationAddress(NotificationMethod, NotificationAddress, NotificationEngine);

                end else begin
                    case (MembershipRole."Member Role") of
                        MembershipRole."Member Role"::ADMIN:
                            CreateNotification := GetMemberNotificationAddress(MembershipNotification, MembershipRole."Membership Entry No.", MembershipRole."Member Entry No.", NotificationMethod, NotificationAddress, NotificationEngine);
                        MembershipRole."Member Role"::MEMBER:
                            CreateNotification := GetMemberNotificationAddress(MembershipNotification, MembershipRole."Membership Entry No.", MembershipRole."Member Entry No.", NotificationMethod, NotificationAddress, NotificationEngine);
                        MembershipRole."Member Role"::DEPENDENT:
                            if (MembershipNotification."Target Member Role" = MembershipNotification."Target Member Role"::ALL_MEMBERS) then
                                CreateNotification := GetGuardianNotificationAddress(MembershipNotification, MembershipRole."Membership Entry No.", NotificationMethod, NotificationAddress, NotificationEngine);
                        MembershipRole."Member Role"::GUARDIAN:
                            if (MembershipNotification."Target Member Role" in [MembershipNotification."Target Member Role"::ALL_ADMINS, MembershipNotification."Target Member Role"::FIRST_ADMIN]) then
                                CreateNotification := GetMemberNotificationAddress(MembershipNotification, MembershipRole."Membership Entry No.", MembershipRole."Member Entry No.", NotificationMethod, NotificationAddress, NotificationEngine);
                    end;
                end;

                if (CreateNotification) then
                    CreateNotificationEntry(MembershipNotification, MembershipRole."Membership Entry No.", MembershipRole."Member Entry No.", NotificationMethod, NotificationAddress, NotificationEngine);

            until ((MembershipRole.Next() = 0) or (MembershipNotification."Target Member Role" = MembershipNotification."Target Member Role"::FIRST_ADMIN));
        end;
    end;

    local procedure CreateNotificationEntry(MembershipNotification: Record "NPR MM Membership Notific."; MembershipEntryNo: Integer; MemberEntryNo: Integer; NotificationMethod: Option; NotificationAddress: Text[100]; NotificationEngine: Option): Boolean
    var
        MembershipRole: Record "NPR MM Membership Role";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        TempMemberNotificationEntryBuffer: Record "NPR MMMemberNotificEntryBuf" temporary;
        Membership: Record "NPR MM Membership";
        Member: Record "NPR MM Member";
        MemberCard: Record "NPR MM Member Card";
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        MembershipSetup: Record "NPR MM Membership Setup";
        MembershipAlterationSetup: Record "NPR MM Members. Alter. Setup";
        MemberCommunity: Record "NPR MM Member Community";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipEntry: Record "NPR MM Membership Entry";
        LoyaltyPointSetup: Record "NPR MM Loyalty Point Setup";
        Coupon: Record "NPR NpDc Coupon";
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        AzureLog: Record "NPR MM AzureMemberUpdateLog";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
        NewEmailExperienceFeature: Codeunit "NPR NewEmailExpFeature";
        EMailLbl: Label '%1?email=%2', Locked = true;
        RenewToItemNo: Code[20];
        AlterationSystemId: Guid;
        ReasonText: Text;
        NpDesignerSetup: Record "NPR NPDesignerSetup";
        NpDesignerFacade: Codeunit "NPR NPDesignerManifestFacade";
    begin
        NotificationSetup.Get(MembershipNotification."Notification Code");

        MembershipRole.Get(MembershipEntryNo, MemberEntryNo);
        Membership.Get(MembershipRole."Membership Entry No.");
        Member.Get(MembershipRole."Member Entry No.");
        if (not NpDesignerSetup.Get()) then
            NpDesignerSetup.Init();

        MembershipRole.CalcFields("Membership Code", "External Membership No.");

        if (Member.Blocked) then
            exit(false);

        if (MemberNotificationEntry.Get(MembershipNotification."Entry No.", Member."Entry No.")) then begin
            if ((MemberNotificationEntry.Blocked) or
                (not (MemberNotificationEntry."Notification Send Status" = MemberNotificationEntry."Notification Send Status"::SENT))) then
                MemberNotificationEntry.Delete();
        end;

        MemberNotificationEntry.Init();
        MemberNotificationEntry.TransferFields(MembershipNotification, true);

        MemberNotificationEntry."Auto-Renew" := Membership."Auto-Renew";
        MemberNotificationEntry."Auto-Renew External Data" := Membership."Auto-Renew External Data";
        MemberNotificationEntry."Auto-Renew Payment Method Code" := Membership."Auto-Renew Payment Method Code";
        MemberNotificationEntry."Customer No." := Membership."Customer No.";

        MemberNotificationEntry."Member Entry No." := Member."Entry No.";
        MemberNotificationEntry."External Member No." := Member."External Member No.";
        MemberNotificationEntry."E-Mail Address" := Member."E-Mail Address";
        MemberNotificationEntry."First Name" := Member."First Name";
        MemberNotificationEntry."Middle Name" := Member."Middle Name";
        MemberNotificationEntry."Last Name" := Member."Last Name";
        MemberNotificationEntry."Display Name" := Member."Display Name";
        MemberNotificationEntry.Address := Member.Address;
        MemberNotificationEntry."Post Code Code" := Member."Post Code Code";
        MemberNotificationEntry.City := Member.City;
        MemberNotificationEntry."Country Code" := Member."Country Code";
        MemberNotificationEntry.Country := Member.Country;
        MemberNotificationEntry.PreferredLanguageCode := Member.PreferredLanguageCode;
        MemberNotificationEntry.Birthday := Member.Birthday;
        MemberNotificationEntry."Phone No." := Member."Phone No.";

        MemberNotificationEntry."Contact No." := MembershipRole."Contact No.";
        MemberNotificationEntry."Community Code" := MembershipRole."Community Code";
        MemberNotificationEntry."Membership Code" := MembershipRole."Membership Code";
        MemberNotificationEntry."External Membership No." := MembershipRole."External Membership No.";

        if (MemberCommunity.Get(MemberNotificationEntry."Community Code")) then
            MemberNotificationEntry."Community Description" := MemberCommunity.Description;

        if (MembershipSetup.Get(MemberNotificationEntry."Membership Code")) then
            MemberNotificationEntry."Membership Description" := MembershipSetup.Description;

        if (MembershipNotification."Member Card Entry No." = 0) then begin
            MemberCard.SetFilter("Membership Entry No.", '=%1', MembershipRole."Membership Entry No.");
            MemberCard.SetFilter("Member Entry No.", '=%1', MembershipRole."Member Entry No.");
            MemberCard.SetFilter(Blocked, '=%1', false);
        end else begin
            MemberCard.SetFilter("Entry No.", '=%1', MembershipNotification."Member Card Entry No.");
        end;

        if (MemberCard.FindLast()) then begin
            MemberNotificationEntry."External Member Card No." := MemberCard."External Card No.";
            MemberNotificationEntry."Pin Code" := MemberCard."Pin Code";
            MemberNotificationEntry."Card Valid Until" := MemberCard."Valid Until";
        end;

        if (NotificationSetup.Type = NotificationSetup.Type::WELCOME) then begin
            MembershipManagement.GetMembershipValidDate(MembershipNotification."Membership Entry No.",
              MembershipNotification."Date To Notify" + Abs(NotificationSetup."Days Before"),
              MemberNotificationEntry."Membership Valid From",
              MemberNotificationEntry."Membership Valid Until");

            MembershipManagement.GetConsecutiveTimeFrame(MembershipNotification."Membership Entry No.",
              MembershipNotification."Date To Notify" + Abs(NotificationSetup."Days Before"),
              MemberNotificationEntry."Membership Consecutive From",
              MemberNotificationEntry."Membership Consecutive Until");
        end else begin

            MembershipManagement.GetMembershipValidDate(MembershipNotification."Membership Entry No.",
              MembershipNotification."Date To Notify",
              MemberNotificationEntry."Membership Valid From",
              MemberNotificationEntry."Membership Valid Until");

            MembershipManagement.GetConsecutiveTimeFrame(MembershipNotification."Membership Entry No.", MembershipNotification."Date To Notify",
              MemberNotificationEntry."Membership Consecutive From",
              MemberNotificationEntry."Membership Consecutive Until");
        end;


        MembershipEntry.SetFilter("Membership Entry No.", '=%1', Membership."Entry No.");
        MembershipEntry.SetFilter(Blocked, '=%1', false);
        MembershipEntry.SetFilter("Valid From Date", '=%1', MemberNotificationEntry."Membership Valid From");
        MembershipEntry.SetFilter("Valid Until Date", '=%1', MemberNotificationEntry."Membership Valid Until");
        if (not MembershipEntry.FindLast()) then
            MembershipEntry.Init();
        MemberNotificationEntry."Item No." := MembershipEntry."Item No.";

        if (MemberNotificationEntry."Card Valid Until" = 0D) then
            MemberNotificationEntry."Card Valid Until" := MemberNotificationEntry."Membership Valid Until";

        // figure out if this is a renewal notification if the membership code will change due to age constraints
        if (MembershipNotification."Notification Trigger" in [MembershipNotification."Notification Trigger"::RENEWAL, MembershipNotification."Notification Trigger"::MEMBERSHIP_CHANGE_ON_AGE_CONSTRAINT]) then begin
            if (MembershipManagement.SelectAutoRenewRule(MembershipEntry, RenewToItemNo, AlterationSystemId, ReasonText)) then begin
                if (MembershipAlterationSetup.GetBySystemId(AlterationSystemId)) then begin
                    MemberNotificationEntry.NextMembershipCode := MembershipAlterationSetup."From Membership Code";
                    MemberNotificationEntry.NextMembershipDescription := MembershipAlterationSetup.Description;
                    MemberNotificationEntry.NextActivationDate := Today();
                    if (MembershipEntry."Valid Until Date" >= Today()) then
                        MemberNotificationEntry.NextActivationDate := CalcDate('<+1D>', MembershipEntry."Valid Until Date");
                end;
            end;
        end;

        // Engine, Method and Address
        MemberNotificationEntry."Notification Engine" := NotificationEngine;
        MemberNotificationEntry."Notification Method" := NotificationMethod;
        MemberNotificationEntry.Address := NotificationAddress;

        if (MembershipNotification."Notification Method Source" = MembershipNotification."Notification Method Source"::EXTERNAL) then
            MemberNotificationEntry."Notification Method" := MemberNotificationEntry."Notification Method"::MANUAL;

        MemberNotificationEntry."Include NP Pass" := ((MembershipSetup."Enable NP Pass Integration") and (MembershipNotification."Include NP Pass"));

        MembershipRole."Notification Token" := GenerateNotificationToken();
        MembershipRole.Modify();
        MemberNotificationEntry."Notification Token" := MembershipRole."Notification Token";

        MemberNotificationEntry."Magento Get Password URL" := NotificationSetup."Fallback Magento PW URL";
        if (Member."E-Mail Address" <> '') then
            MemberNotificationEntry."Magento Get Password URL" := StrSubstNo(EMailLbl, NotificationSetup."Fallback Magento PW URL", Member."E-Mail Address");

        if (NotificationSetup."Generate Magento PW URL") then
            RequestMagentoPasswordUrl(Membership."Customer No.", MembershipRole."Contact No.", Member."E-Mail Address", MemberNotificationEntry."Magento Get Password URL", MemberNotificationEntry."Failed With Message");

        if (MembershipNotification."Coupon No." <> '') then begin
            Coupon.Init();
            if (not Coupon.Get(MembershipNotification."Coupon No.")) then begin
                if (LoyaltyPointSetup.GetBySystemId(MembershipNotification."Loyalty Point Setup Id")) then begin
                    Coupon.Description := CopyStr(LoyaltyPointSetup.Description, 1, MaxStrLen(Coupon.Description));
                    Coupon."Discount %" := LoyaltyPointSetup."Discount %";
                    Coupon."Discount Amount" := LoyaltyPointSetup."Discount Amount";
                    Coupon."Discount Type" := LoyaltyPointSetup."Discount Type";
                end;
            end;
            MemberNotificationEntry."Coupon Reference No." := Coupon."Reference No.";
            MemberNotificationEntry."Coupon Description" := Coupon.Description;
            MemberNotificationEntry."Coupon Discount %" := Coupon."Discount %";
            MemberNotificationEntry."Coupon Discount Amount" := Coupon."Discount Amount";
            MemberNotificationEntry."Coupon Discount Type" := Coupon."Discount Type";
            MemberNotificationEntry."Coupon Ending Date" := Coupon."Ending Date";
            MemberNotificationEntry."Coupon Starting Date" := Coupon."Starting Date";
        end;

        // Azure Member SignUp
        if (MembershipNotification.AzureRegistrationSetupCode <> '') then begin
            if (AzureRegistrationSetup.Get(MembershipNotification.AzureRegistrationSetupCode)) then begin
                MemberNotificationEntry.DataSubjectId := MembershipRole."GDPR Data Subject Id";
                MemberNotificationEntry.AzureRegistrationSetupCode := MembershipNotification.AzureRegistrationSetupCode;

                if ((MemberNotificationEntry."Notification Engine" = MemberNotificationEntry."Notification Engine"::NATIVE) and
                    (NewEmailExperienceFeature.IsFeatureEnabled())) then begin
                    if (AzureRegistrationSetup.NPEmailTemplate <> '') then
                        MemberNotificationEntry."Template Filter Value" := AzureRegistrationSetup.NPEmailTemplate
                    else
                        if ((AzureRegistrationSetup.AllowAnonymousWallet) and (NotificationSetup."Include NP Pass")) then
                            MemberNotificationEntry."Template Filter Value" := AzureRegistrationSetup.EmailTemplate;
                end else
                    MemberNotificationEntry."Template Filter Value" := AzureRegistrationSetup.EmailTemplate;

                if (AzureRegistrationSetup.Provider = AzureRegistrationSetup.Provider::Azure) then
                    MemberNotificationEntry.ClientSignUpUrl := CopyStr(
                        AzureMemberRegistration.BuildSignUpUrl(AzureRegistrationSetup, MembershipRole."GDPR Data Subject Id", Member."First Name", Member."Phone No."),
                        1, MaxStrLen(MemberNotificationEntry.ClientSignUpUrl));
                if (MemberNotificationEntry."Notification Method" = MemberNotificationEntry."Notification Method"::SMS) then
                    MemberNotificationEntry."Template Filter Value" := AzureRegistrationSetup.SMSTemplate;

                AzureLog.SetupCode := MembershipNotification.AzureRegistrationSetupCode;
                AzureLog.DataSubjectId := MemberNotificationEntry.DataSubjectId;
                AzureLog.NotificationAddress := Member."Phone No.";
                AzureLog.RequestCreated := CurrentDateTime();
                AzureLog.Insert();
            end;
        end;

        if ((NpDesignerSetup.EnableManifest) and (NotificationSetup.ManifestAsset <> NotificationSetup.ManifestAsset::NONE)) then begin
            if (MembershipNotification.NPDesignerTemplateId = '') then begin
                MembershipNotification.NPDesignerTemplateId := NotificationSetup.NPDesignerTemplateId;
                MembershipNotification.NPDesignerTemplateLabel := NotificationSetup.NPDesignerTemplateLabel;
            end;

            MemberNotificationEntry.ManifestId := NpDesignerFacade.CreateManifest();
            if (not IsNullGuid(MemberNotificationEntry.ManifestId)) then begin
                NpDesignerFacade.SetPreferredRenderingLanguage(MemberNotificationEntry.ManifestId, Member.PreferredLanguageCode);
                case NotificationSetup.ManifestAsset of
                    NotificationSetup.ManifestAsset::MEMBERSHIP:
                        NpDesignerFacade.AddAssetToManifest(MemberNotificationEntry.ManifestId, Database::"NPR MM Membership", Membership.SystemId, Membership."External Membership No.", MembershipNotification.NPDesignerTemplateId);
                    NotificationSetup.ManifestAsset::MEMBER:
                        NpDesignerFacade.AddAssetToManifest(MemberNotificationEntry.ManifestId, Database::"NPR MM Member", Member.SystemId, Member."External Member No.", MembershipNotification.NPDesignerTemplateId);
                    NotificationSetup.ManifestAsset::MEMBERSHIP_CARD:
                        if (MemberCard."Entry No." <> 0) then
                            NpDesignerFacade.AddAssetToManifest(MemberNotificationEntry.ManifestId, Database::"NPR MM Member Card", MemberCard.SystemId, MemberCard."External Card No.", MembershipNotification.NPDesignerTemplateId);
                end;
            end;
        end;

        if (not MemberNotificationEntry.Insert()) then
            exit(false);

        TempMemberNotificationEntryBuffer.TransferFields(MemberNotificationEntry, true);
        TempMemberNotificationEntryBuffer.SystemId := MemberNotificationEntry.SystemId;
        TempMemberNotificationEntryBuffer.Insert();
        OnAfterMemberNotificationEntryInsert(TempMemberNotificationEntryBuffer);

        exit(true);
    end;

    local procedure GetGuardianNotificationAddress(MembershipNotification: Record "NPR MM Membership Notific."; MembershipEntryNo: Integer; var NotificationMethod: Option; var NotificationAddress: Text[100]; var NotificationEngine: Option): Boolean
    var
        MembershipRole: Record "NPR MM Membership Role";
        Member: Record "NPR MM Member";
    begin
        MembershipRole.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipRole.SetFilter("Member Role", '=%1', MembershipRole."Member Role"::GUARDIAN);
        if (not MembershipRole.FindSet()) then
            exit(false);

        repeat
            if (Member.Get(MembershipRole."Member Entry No.")) then
                if (not Member.Blocked) then
                    exit(GetMemberNotificationAddress(MembershipNotification, MembershipRole."Membership Entry No.", MembershipRole."Member Entry No.", NotificationMethod, NotificationAddress, NotificationEngine));
        until (MembershipRole.Next() = 0);
        exit(false);
    end;

    local procedure SetWalletNotificationAddress(var NotificationMethod: Option; var NotificationAddress: Text[100]; var NotificationEngine: Option): Boolean
    var
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
    begin
        NotificationMethod := MemberNotificationEntry."Notification Method"::WALLET;
        NotificationAddress := '';
        NotificationEngine := MemberNotificationEntry."Notification Engine"::NATIVE;
        exit(true);
    end;

    local procedure GetMemberNotificationAddress(MembershipNotification: Record "NPR MM Membership Notific."; MembershipEntryNo: Integer; MemberEntryNo: Integer; var NotificationMethod: Option; var NotificationAddress: Text[100]; var NotificationEngine: Option) FoundAddress: Boolean
    var
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        Method: Code[10];
    begin
        case (MembershipNotification."Notification Trigger") of
            MembershipNotification."Notification Trigger"::WELCOME:
                FoundAddress := MembershipManagement.GetCommunicationMethod_Welcome(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::RENEWAL:
                FoundAddress := MembershipManagement.GetCommunicationMethod_Renew(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::WALLET_CREATE:
                FoundAddress := MembershipManagement.GetCommunicationMethod_MemberCard(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::WALLET_UPDATE:
                FoundAddress := MembershipManagement.GetCommunicationMethod_MemberCard(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::COUPON:
                FoundAddress := MembershipManagement.GetCommunicationMethod_Coupon(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::ACHIEVEMENT:
                FoundAddress := MembershipManagement.GetCommunicationMethod_Coupon(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::RENEWAL_SUCCESS:
                FoundAddress := MembershipManagement.GetCommunicationMethod_RenewalSuccess(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::RENEWAL_FAILURE:
                FoundAddress := MembershipManagement.GetCommunicationMethod_RenewalFailure(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::AUTORENEWAL_ENABLED:
                FoundAddress := MembershipManagement.GetCommunicationMethod_AutoRenewalEnabled(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::AUTORENEWAL_DISABLED:
                FoundAddress := MembershipManagement.GetCommunicationMethod_AutoRenewalDisabled(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::PAYMENT_METHOD_COLLECTION:
                FoundAddress := MembershipManagement.GetCommunicationMethod_PaymentMethodCollect(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::MEMBERSHIP_CHANGE_ON_AGE_CONSTRAINT:
                FoundAddress := MembershipManagement.GetCommunicationMethod_Renew(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            MembershipNotification."Notification Trigger"::TERMINATION_REQUESTED:
                FoundAddress := MembershipManagement.GetCommunicationMethod_TerminationRequested(MemberEntryNo, MembershipEntryNo, Method, NotificationAddress, NotificationEngine);
            else
                Error(NOT_IMPLEMENTED, MembershipNotification.FieldCaption("Notification Trigger"), MembershipNotification."Notification Trigger");
        end;

        case Method of
            'SMS':
                NotificationMethod := MemberNotificationEntry."Notification Method"::SMS;
            'W-SMS':
                NotificationMethod := MemberNotificationEntry."Notification Method"::SMS;
            'EMAIL':
                NotificationMethod := MemberNotificationEntry."Notification Method"::EMAIL;
            'W-EMAIL':
                NotificationMethod := MemberNotificationEntry."Notification Method"::EMAIL;
            else
                NotificationMethod := MemberNotificationEntry."Notification Method"::NONE;
        end;
    end;

    // WALLET_UPDATE only refreshes the pass. WALLET_CREATE exists to deliver the link, so without one it stays FAILED;
    // other messages (welcome, coupon) still go out without the link.
    local procedure SendsMessage(MemberNotificationEntry: Record "NPR MM Member Notific. Entry"; NpPassIssued: Boolean): Boolean
    begin
        case MemberNotificationEntry."Notification Trigger" of
            MemberNotificationEntry."Notification Trigger"::WALLET_UPDATE:
                exit(false);
            MemberNotificationEntry."Notification Trigger"::WALLET_CREATE:
                exit(NpPassIssued);
        end;
        exit(true);
    end;

    local procedure NotifyRecipients(MembershipNotification: Record "NPR MM Membership Notific.")
    var
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotificationEntry2: Record "NPR MM Member Notific. Entry";
        ResponseMessage: Text;
        SendStatus: Option;
        AzureUpdateOrAzureSkip: Boolean;
        NpPassIssued: Boolean;
    begin

        MemberNotificationEntry.SetFilter("Notification Entry No.", '=%1', MembershipNotification."Entry No.");
        MemberNotificationEntry.SetFilter("Notification Send Status", '=%1', MemberNotificationEntry."Notification Send Status"::PENDING);
        MemberNotificationEntry.SetFilter(Blocked, '=%1', false);

        if (MemberNotificationEntry.FindSet()) then begin
            Commit();
            repeat

                MemberNotificationEntry2.Get(MemberNotificationEntry."Notification Entry No.", MemberNotificationEntry."Member Entry No.");

                ResponseMessage := '';
                NpPassIssued := true;
                SendStatus := MemberNotificationEntry2."Notification Send Status"::FAILED;
                MemberNotificationEntry2."Notification Send Status" := SendStatus;
                MemberNotificationEntry2."Notification Sent At" := CurrentDateTime();
                MemberNotificationEntry2."Notification Sent By User" := CopyStr(UserId, 1, MaxStrLen(MemberNotificationEntry2."Notification Sent By User"));
                MemberNotificationEntry2."Failed With Message" := 'Failed during processing of send message. (Preemptive message.)';
                MemberNotificationEntry2.Modify();
                Commit();

                case MemberNotificationEntry2."Notification Method" of
                    MemberNotificationEntry2."Notification Method"::NONE:
                        begin
                            SendStatus := MemberNotificationEntry2."Notification Send Status"::NOT_SENT;
                        end;

                    MemberNotificationEntry2."Notification Method"::WALLET:
                        begin
                            NpPassIssued := CreateNpPass(MemberNotificationEntry2);
                            MemberNotificationEntry2.Modify();
                            if (NpPassIssued) then
                                SendStatus := MemberNotificationEntry2."Notification Send Status"::SENT;
                        end;

                    MemberNotificationEntry2."Notification Method"::EMAIL:
                        begin
                            if (MemberNotificationEntry2."Include NP Pass") then begin
                                NpPassIssued := CreateNpPass(MemberNotificationEntry2);
                                MemberNotificationEntry2.Modify();
                                if (NpPassIssued and (MemberNotificationEntry2."Notification Trigger" = MemberNotificationEntry2."Notification Trigger"::WALLET_UPDATE)) then
                                    SendStatus := MemberNotificationEntry2."Notification Send Status"::SENT;
                            end;

                            if (SendsMessage(MemberNotificationEntry2, NpPassIssued)) then begin
                                AzureUpdateOrAzureSkip := SendDataSubjectIdToAzure(MemberNotificationEntry2);
                                if (not AzureUpdateOrAzureSkip) then
                                    ResponseMessage := MemberNotificationEntry2."Failed With Message";
                                if ((AzureUpdateOrAzureSkip) and (SendMail(MemberNotificationEntry2, ResponseMessage))) then
                                    SendStatus := MemberNotificationEntry2."Notification Send Status"::SENT;
                            end;
                        end;

                    MemberNotificationEntry2."Notification Method"::SMS:
                        begin
                            if (MemberNotificationEntry2."Include NP Pass") then begin
                                NpPassIssued := CreateNpPass(MemberNotificationEntry2);
                                MemberNotificationEntry2.Modify();
                                if (NpPassIssued and (MemberNotificationEntry2."Notification Trigger" = MemberNotificationEntry2."Notification Trigger"::WALLET_UPDATE)) then
                                    SendStatus := MemberNotificationEntry2."Notification Send Status"::SENT;
                            end;

                            if (SendsMessage(MemberNotificationEntry2, NpPassIssued)) then begin
                                AzureUpdateOrAzureSkip := SendDataSubjectIdToAzure(MemberNotificationEntry2);
                                if (not AzureUpdateOrAzureSkip) then
                                    ResponseMessage := MemberNotificationEntry2."Failed With Message";
                                if ((AzureUpdateOrAzureSkip) and (SendSMS(MemberNotificationEntry2, ResponseMessage))) then
                                    SendStatus := MemberNotificationEntry2."Notification Send Status"::SENT;
                            end;
                        end;

                    MemberNotificationEntry2."Notification Method"::MANUAL:
                        begin
                            if (MemberNotificationEntry2."Include NP Pass") then
                                NpPassIssued := CreateNpPass(MemberNotificationEntry2);
                            if (not SendDataSubjectIdToAzure(MemberNotificationEntry2)) then
                                ResponseMessage := MemberNotificationEntry2."Failed With Message"
                            else
                                if (NpPassIssued) then
                                    SendStatus := MemberNotificationEntry2."Notification Send Status"::SENT;
                        end;

                    else
                        Error(NOT_IMPLEMENTED, MemberNotificationEntry2.FieldCaption("Notification Method"), MemberNotificationEntry2."Notification Method");
                end;

                // Keep both the NP Passes reason (set by CreateNpPass) and a send error, so neither hides the other.
                if (not NpPassIssued) and (SendStatus <> MemberNotificationEntry2."Notification Send Status"::SENT) then
                    if (ResponseMessage = '') then
                        ResponseMessage := MemberNotificationEntry2."Failed With Message"
                    else
                        ResponseMessage := MemberNotificationEntry2."Failed With Message" + ' ' + ResponseMessage;
                MemberNotificationEntry2."Failed With Message" := CopyStr(ResponseMessage, 1, MaxStrLen(MemberNotificationEntry2."Failed With Message"));
                MemberNotificationEntry2."Notification Send Status" := SendStatus;
                MemberNotificationEntry2.Modify();
                Commit();

            until (MemberNotificationEntry.Next() = 0);
        end;
    end;

    local procedure SendDataSubjectIdToAzure(var MemberNotificationEntry: Record "NPR MM Member Notific. Entry") AzureInsert: Boolean
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        if (MemberNotificationEntry.AzureRegistrationSetupCode = '') then
            exit(true); // Not for Azure

        if (not AzureRegistrationSetup.Get(MemberNotificationEntry.AzureRegistrationSetupCode)) then
            exit(false); // Intended for Azure - but setup is missing 

        if (not AzureRegistrationSetup.Enabled) then
            exit(true); // Not for Azure (disabled)

        AzureInsert := AzureMemberRegistration.CreateMemberSignUpReference(MemberNotificationEntry);
        if (not AzureInsert) then begin
            MemberNotificationEntry."Failed With Message" := CopyStr(GetLastErrorText(), 1, MaxStrLen(MemberNotificationEntry."Failed With Message"));
            exit(false);
        end;

        MemberNotificationEntry.Modify();

        exit(AzureInsert);
    end;

    local procedure CreateNextNotification(MembershipNotification: Record "NPR MM Membership Notific.")
    var
        MembershipNotification2: Record "NPR MM Membership Notific.";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        NotificationSetup2: Record "NPR MM Member Notific. Setup";
    begin

        NotificationSetup.Get(MembershipNotification."Notification Code");

        if (NotificationSetup."Next Notification Code" = '') then
            exit;

        if (not NotificationSetup2.Get(NotificationSetup."Next Notification Code")) then
            exit;

        MembershipNotification2.Init();
        MembershipNotification2."Entry No." := 0;
        MembershipNotification2."Membership Entry No." := MembershipNotification."Membership Entry No.";
        MembershipNotification2."Notification Code" := NotificationSetup2.Code;
        MembershipNotification2."Notification Trigger" := MembershipNotification."Notification Trigger";

        case MembershipNotification."Notification Trigger" of
            MembershipNotification."Notification Trigger"::RENEWAL:
                MembershipNotification2."Date To Notify" := MembershipNotification."Date To Notify" + NotificationSetup."Days Before" - NotificationSetup2."Days Before";

            MembershipNotification."Notification Trigger"::WELCOME:
                MembershipNotification2."Date To Notify" := MembershipNotification."Date To Notify" - NotificationSetup."Days Past" + NotificationSetup2."Days Past";

            else
                Error(NOT_IMPLEMENTED, MembershipNotification.FieldCaption("Notification Trigger"), MembershipNotification."Notification Trigger");
        end;

        MembershipNotification2."Template Filter Value" := NotificationSetup2."Template Filter Value";
        MembershipNotification2."Target Member Role" := NotificationSetup2."Target Member Role";
        MembershipNotification2.Insert();
    end;

    local procedure SendMail(MemberNotificationEntry: Record "NPR MM Member Notific. Entry"; var ResponseMessage: Text): Boolean
    var
        RecordRef: RecordRef;
        EMailMgt: Codeunit "NPR E-mail Management";
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
        NPEmail: Codeunit "NPR NP Email";
        NewEmailExperienceFeature: Codeunit "NPR NewEmailExpFeature";
#endif
    begin

        RecordRef.GetTable(MemberNotificationEntry);
        ResponseMessage := 'E-Mail address is missing.';

        if (MemberNotificationEntry."E-Mail Address" <> '') then begin
            case MemberNotificationEntry."Notification Engine" OF
                MemberNotificationEntry."Notification Engine"::M2_EMAILER:
                    ResponseMessage := SendEmailUsingM2Engine(MemberNotificationEntry);
                MemberNotificationEntry."Notification Engine"::NATIVE:
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
                    if (NewEmailExperienceFeature.IsFeatureEnabled()) then begin
                        ResponseMessage := '';
                        if (not NPEmail.TrySendEmail(MemberNotificationEntry."Template Filter Value", MemberNotificationEntry, MemberNotificationEntry."E-Mail Address", MemberNotificationEntry.PreferredLanguageCode)) then begin
                            ResponseMessage := GetLastErrorText();
                            exit(false);
                        end;
                    end else
#endif
                        EMailMgt.AttemptSendEmail(RecordRef, MemberNotificationEntry."E-Mail Address", ResponseMessage);
            end;
        end;

        if (ResponseMessage <> '') then
            EmitMemberNotificationTelemetry(MemberNotificationEntry, ResponseMessage);

        exit(ResponseMessage = '');
    end;

    local procedure SendSMS(MemberNotificationEntry: Record "NPR MM Member Notific. Entry"; var ResponseMessage: Text): Boolean
    var
        RecordRef: RecordRef;
        SMSManagement: Codeunit "NPR SMS Management";
        SMSTemplateHeader: Record "NPR SMS Template Header";
        SmsBody: Text;
    begin

        RecordRef.GetTable(MemberNotificationEntry);

        if (MemberNotificationEntry."Phone No." = '') then
            ResponseMessage := 'Phone number is missing.';

        if (DelChr(MemberNotificationEntry."Phone No.", '<=>', '+1234567890 ') <> '') then begin
            ResponseMessage := 'Phone number is not valid.';
            exit(false);
        end;

        if (MemberNotificationEntry."Phone No." <> '') then begin
            Commit();
            ResponseMessage := 'Template not found.';
            if (SMSManagement.FindTemplate(RecordRef, SMSTemplateHeader)) then begin
                SmsBody := SMSManagement.MakeMessage(SMSTemplateHeader, MemberNotificationEntry);
                SMSManagement.SendSMS(MemberNotificationEntry."Phone No.", SMSTemplateHeader."Alt. Sender", SmsBody);
                ResponseMessage := '';
            end;
        end;

        if (ResponseMessage <> '') then
            EmitMemberNotificationTelemetry(MemberNotificationEntry, ResponseMessage);

        exit(ResponseMessage = '');
    end;

    internal procedure AddMemberWelcomeNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; var NotificationEntryNoList: List of [Integer])
    var
        MembershipEntry: Record "NPR MM Membership Entry";
    begin
        MembershipEntry.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipEntry.SetFilter(Context, '=%1', MembershipEntry.Context::NEW);
        if (not MembershipEntry.FindFirst()) then
            MembershipEntry.Init();

        AddMemberWelcomeNotification(MembershipEntryNo, MemberEntryNo, MembershipEntry."Item No.", NotificationEntryNoList);
    end;

    internal procedure AddMemberWelcomeNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; MembershipSaleItemNo: Code[20]; var NotificationEntryNoList: List of [Integer])
    var
        MembershipSalesSetup: Record "NPR MM Members. Sales Setup";
    begin
        if (not MembershipSalesSetup.Get(MembershipSalesSetup.Type::ITEM, MembershipSaleItemNo)) then
            MembershipSalesSetup.Init();

        AddMemberWelcomeNotificationWorker(MembershipEntryNo, MemberEntryNo, MembershipSalesSetup.AzureMemberRegSetupCode, NotificationEntryNoList);
    end;

    internal procedure AddMemberWelcomeNotificationWorker(MembershipEntryNo: Integer; MemberEntryNo: Integer; AzureMemberRegSetupCode: Code[10]; var NotificationEntryNoList: List of [Integer])
    var
        Membership: Record "NPR MM Membership";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        AzureMemberRegistration: Boolean;
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
    begin

        Membership.Get(MembershipEntryNo);

        NotificationSetup.SetCurrentKey(Type, "Community Code", "Membership Code", "Days Past");
        NotificationSetup.SetFilter(Type, '=%1', NotificationSetup.Type::WELCOME);
        NotificationSetup.SetFilter("Community Code", '=%1', Membership."Community Code");
        NotificationSetup.SetFilter("Membership Code", '=%1', Membership."Membership Code");
        NotificationSetup.SetFilter("Days Past", '0..');
        if (not NotificationSetup.FindFirst()) then begin
            NotificationSetup.SetFilter("Membership Code", '=%1', '');
            if (not NotificationSetup.FindFirst()) then begin
                NotificationSetup.SetFilter("Community Code", '=%1', '');
                if (not NotificationSetup.FindFirst()) then
                    exit;
            end;
        end;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Member Entry No." := MemberEntryNo;

        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today() + NotificationSetup."Days Past";
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::WELCOME;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";

        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";

        MembershipNotification."Include NP Pass" := NotificationSetup."Include NP Pass";

        AzureMemberRegistration := false;

        if (AzureMemberRegSetupCode <> '') then
            if (AzureRegistrationSetup.Get(AzureMemberRegSetupCode)) then
                AzureMemberRegistration := AzureRegistrationSetup.Enabled;

        if ((AzureMemberRegistration) and (NotificationSetup."Include NP Pass")) then begin
            // We need 2 notifications
            MembershipNotification."Entry No." := 0;
            MembershipNotification."Include NP Pass" := false;
            MembershipNotification.AzureRegistrationSetupCode := AzureMemberRegSetupCode;
            MembershipNotification.Insert();
            NotificationEntryNoList.Add(MembershipNotification."Entry No.");

            if (AzureRegistrationSetup.AllowAnonymousWallet) then begin
                MembershipNotification."Entry No." := 0;
                MembershipNotification."Include NP Pass" := true;
                MembershipNotification.AzureRegistrationSetupCode := '';
                MembershipNotification.Insert();
                NotificationEntryNoList.Add(MembershipNotification."Entry No.");
            end;
        end else begin
            MembershipNotification."Entry No." := 0;
            if (AzureMemberRegistration) then
                MembershipNotification.AzureRegistrationSetupCode := AzureMemberRegSetupCode;
            MembershipNotification.Insert();
            NotificationEntryNoList.Add(MembershipNotification."Entry No.");
        end;

        exit;
    end;

    internal procedure RefreshAllMembershipRenewalNotifications(MembershipCode: Code[20])
    var
        Membership: Record "NPR MM Membership";
        MembershipEntry: Record "NPR MM Membership Entry";
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
        Window: Dialog;
        CurrentCount: Integer;
        MaxCount: Integer;
    begin

        Membership.SetFilter("Membership Code", '=%1', MembershipCode);
        if (Membership.FindSet()) then begin
            if (GuiAllowed()) then
                Window.Open(REFRESH_NOTIFICATION, CurrentCount);

            MaxCount := Membership.Count();
            MembershipSetup.Get(MembershipCode);
            CommunitySetup.Get(MembershipSetup."Community Code");

            repeat

                MembershipEntry.SetFilter("Membership Entry No.", '=%1', Membership."Entry No.");
                MembershipEntry.SetFilter(Blocked, '=%1', false);
                MembershipEntry.SetFilter(Context, '%1..%2|%3', MembershipEntry.Context::NEW, MembershipEntry.Context::EXTEND, MembershipEntry.Context::AUTORENEW);

                if (MembershipEntry.FindLast()) then
                    if (MembershipEntry."Valid Until Date" > Today()) then
                        AddMembershipRenewalNotificationWorker(MembershipEntry, MembershipSetup, CommunitySetup);

                if (GuiAllowed()) then
                    Window.Update(1, Round(CurrentCount / MaxCount * 100, 1));

                CurrentCount += 1;

            until (Membership.Next() = 0);

            if (GuiAllowed()) then
                Window.Close();
        end;

    end;

    procedure AddMembershipRenewalNotification(MembershipLedgerEntry: Record "NPR MM Membership Entry")
    var
        Membership: Record "NPR MM Membership";
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
        MembershipAlterationSetup: Record "NPR MM Members. Alter. Setup";
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        RenewToItemNo: Code[20];
        AlterationSystemId: Guid;
        ReasonText: Text;
    begin

        Membership.Get(MembershipLedgerEntry."Membership Entry No.");
        MembershipSetup.Get(Membership."Membership Code");
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddMembershipRenewalNotificationWorker(MembershipLedgerEntry, MembershipSetup, CommunitySetup);

        // Check if we need to add a membership change notification  due to age constraints
        if (not MembershipManagement.SelectAutoRenewRule(MembershipLedgerEntry, RenewToItemNo, AlterationSystemId, ReasonText)) then
            exit;

        if (not MembershipAlterationSetup.GetBySystemId(AlterationSystemId)) then
            exit;

        if (MembershipAlterationSetup."From Membership Code" = Membership."Membership Code") then
            exit; // No change in membership code

        AddMembershipChangeNotificationWorker(MembershipLedgerEntry, MembershipSetup, CommunitySetup);
    end;

    internal procedure CancelPendingNotification(MembershipEntryNo: Integer; NotificationTrigger: Enum "NPR MM NotificationTrigger")
    var
        MembershipNotificationRead: Record "NPR MM Membership Notific.";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        MembershipNotificationRead.SetLoadFields("Entry No.");
        MembershipNotificationRead.SetCurrentKey("Membership Entry No.");
        MembershipNotificationRead.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipNotificationRead.SetFilter("Notification Trigger", '=%1', NotificationTrigger);
        MembershipNotificationRead.SetFilter("Notification Status", '=%1', MembershipNotificationRead."Notification Status"::PENDING);

        if (MembershipNotificationRead.FindSet()) then begin
            MembershipNotification.SetLoadFields("Entry No.", "Notification Status", "Notification Processed At", "Notification Processed By User");// BC cop is an idiot for not allowing checking meta data length (AA0242)
            repeat
                if (MembershipNotification.Get(MembershipNotificationRead."Entry No.")) then begin
                    MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::CANCELED;
                    MembershipNotification."Notification Processed At" := CurrentDateTime();
                    MembershipNotification."Notification Processed By User" := CopyStr(UserId(), 1, MaxStrLen(MembershipNotification."Notification Processed By User"));
                    MembershipNotification.Modify();
                end;
            until (MembershipNotificationRead.Next() = 0);
        end;
    end;

    local procedure GetDaysBeforeNotificationSetupByTrigger(Membership: Record "NPR MM Membership"; NotificationTrigger: Enum "NPR MM NotificationTrigger"; NumberOfDaysInAdvance: Integer; var NotificationSetup: Record "NPR MM Member Notific. Setup"): Boolean
    begin
        NotificationSetup.SetCurrentKey(Type, "Community Code", "Membership Code", "Days Before");
        NotificationSetup.SetFilter(Type, '=%1', NotificationTrigger);
        NotificationSetup.SetFilter("Community Code", '=%1', Membership."Community Code");
        NotificationSetup.SetFilter("Membership Code", '=%1', Membership."Membership Code");
        NotificationSetup.SetFilter("Days Before", '1..%1', NumberOfDaysInAdvance);
        if (not NotificationSetup.FindLast()) then begin
            NotificationSetup.SetFilter("Membership Code", '=%1', '');
            if (not NotificationSetup.FindLast()) then begin
                NotificationSetup.SetFilter("Community Code", '=%1', '');
                if (not NotificationSetup.FindLast()) then
                    exit(false);
            end;
        end;
        exit(true);
    end;

    local procedure GetNotificationSetupByTrigger(CommunityCode: Code[20]; MembershipCode: Code[20]; NotificationTrigger: Enum "NPR MM NotificationTrigger"; var NotificationSetup: Record "NPR MM Member Notific. Setup"): Boolean
    begin
        NotificationSetup.SetCurrentKey(Type, "Community Code", "Membership Code", "Days Before");
        NotificationSetup.SetFilter(Type, '=%1', NotificationTrigger);
        NotificationSetup.SetFilter("Community Code", '=%1', CommunityCode);
        NotificationSetup.SetFilter("Membership Code", '=%1', MembershipCode);
        if (not NotificationSetup.FindLast()) then begin
            NotificationSetup.SetFilter("Membership Code", '=%1', '');
            if (not NotificationSetup.FindLast()) then begin
                NotificationSetup.SetFilter("Community Code", '=%1', '');
                if (not NotificationSetup.FindLast()) then
                    exit(false);
            end;
        end;
        exit(true);
    end;

    local procedure AddMembershipChangeNotificationWorker(MembershipLedgerEntry: Record "NPR MM Membership Entry"; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community")
    var
        Membership: Record "NPR MM Membership";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        DaysToRenewal: Integer;
    begin

        Membership.Get(MembershipLedgerEntry."Membership Entry No.");
        CancelPendingNotification(MembershipLedgerEntry."Membership Entry No.", MembershipNotification."Notification Trigger"::MEMBERSHIP_CHANGE_ON_AGE_CONSTRAINT);

        if (not ((MembershipSetup."Create Renewal Notifications") or (CommunitySetup."Create Renewal Notifications"))) then
            exit;

        DaysToRenewal := MembershipLedgerEntry."Valid Until Date" - Today();
        if (not GetDaysBeforeNotificationSetupByTrigger(Membership, MembershipNotification."Notification Trigger"::MEMBERSHIP_CHANGE_ON_AGE_CONSTRAINT, DaysToRenewal, NotificationSetup)) then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipLedgerEntry."Membership Entry No.";
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := MembershipLedgerEntry."Valid Until Date" - NotificationSetup."Days Before";
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::MEMBERSHIP_CHANGE_ON_AGE_CONSTRAINT;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";

        MembershipNotification.Insert();
    end;


    local procedure AddMembershipRenewalNotificationWorker(MembershipLedgerEntry: Record "NPR MM Membership Entry"; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community")
    var
        Membership: Record "NPR MM Membership";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        DaysToRenewal: Integer;
    begin

        Membership.Get(MembershipLedgerEntry."Membership Entry No.");
        CancelPendingNotification(MembershipLedgerEntry."Membership Entry No.", MembershipNotification."Notification Trigger"::RENEWAL);

        if (not ((MembershipSetup."Create Renewal Notifications") or (CommunitySetup."Create Renewal Notifications"))) then
            exit;

        DaysToRenewal := MembershipLedgerEntry."Valid Until Date" - Today();
        if (not GetDaysBeforeNotificationSetupByTrigger(Membership, MembershipNotification."Notification Trigger"::RENEWAL, DaysToRenewal, NotificationSetup)) then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipLedgerEntry."Membership Entry No.";
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := MembershipLedgerEntry."Valid Until Date" - NotificationSetup."Days Before";
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::RENEWAL;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";

        MembershipNotification.Insert();
    end;

    procedure AddMembershipRenewalSuccessNotification(MembershipLedgerEntry: Record "NPR MM Membership Entry")
    var
        Membership: Record "NPR MM Membership";
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
    begin

        Membership.Get(MembershipLedgerEntry."Membership Entry No.");
        MembershipSetup.Get(Membership."Membership Code");
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddMembershipRenewalSuccessNotificationWorker(MembershipLedgerEntry, MembershipSetup, CommunitySetup);
    end;

    local procedure AddMembershipRenewalSuccessNotificationWorker(MembershipLedgerEntry: Record "NPR MM Membership Entry"; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community")
    var
        Membership: Record "NPR MM Membership";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin

        Membership.Get(MembershipLedgerEntry."Membership Entry No.");
        CancelPendingNotification(MembershipLedgerEntry."Membership Entry No.", MembershipNotification."Notification Trigger"::RENEWAL_SUCCESS);

        if (not ((MembershipSetup."Create Renewal Success Notif") or (CommunitySetup."Create Renewal Success Notif"))) then
            exit;

        if (not GetNotificationSetupByTrigger(Membership."Community Code", Membership."Membership Code", MembershipNotification."Notification Trigger"::RENEWAL_SUCCESS, NotificationSetup)) then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipLedgerEntry."Membership Entry No.";
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today();
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::RENEWAL_SUCCESS;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification."Include NP Pass" := NotificationSetup."Include NP Pass";
        MembershipNotification.Insert();
    end;

    procedure AddMembershipRenewalFailureNotification(MembershipEntryNo: Integer; MembershipCode: Code[20]; RejectedReasonCode: Text[50]; RejectedReasonDescription: Text[250])
    begin
        AddMembershipRenewalFailureNotification(MembershipEntryNo, MembershipCode, RejectedReasonCode, RejectedReasonDescription, '');
    end;

    procedure AddMembershipRenewalFailureNotification(MembershipEntryNo: Integer; MembershipCode: Code[20]; RejectedReasonCode: Text[50]; RejectedReasonDescription: Text[250]; PayByLinkURL: Text[2048])
    var
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
    begin
        MembershipSetup.Get(MembershipCode);
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddMembershipRenewalFailureNotificationWorker(MembershipEntryNo, RejectedReasonCode, RejectedReasonDescription, MembershipSetup, CommunitySetup, PayByLinkURL);
    end;

    local procedure AddMembershipRenewalFailureNotificationWorker(MembershipEntryNo: Integer; RejectedReasonCode: Text[50]; RejectedReasonDescription: Text[250]; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community"; PayByLinkURL: Text[2048])
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin

        CancelPendingNotification(MembershipEntryNo, MembershipNotification."Notification Trigger"::RENEWAL_FAILURE);
        if (not ((MembershipSetup."Create Renewal Failure Notif") or (CommunitySetup."Create Renewal Failure Notif"))) then
            exit;

        if (not GetNotificationSetupByTrigger(CommunitySetup.Code, MembershipSetup.Code, MembershipNotification."Notification Trigger"::RENEWAL_FAILURE, NotificationSetup)) then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today();
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::RENEWAL_FAILURE;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification."Rejected Reason Code" := RejectedReasonCode;
        MembershipNotification."Rejected Reason Description" := RejectedReasonDescription;
        MembershipNotification."Pay by Link URL" := PayByLinkURL;
        MembershipNotification.Insert();
    end;

    procedure AddMembershipPaymentMethodCollectNotification(MembershipEntryNo: Integer; MembershipCode: Code[20]; PayByLinkURL: Text[2048])
    var
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
    begin
        MembershipSetup.Get(MembershipCode);
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddMembershipPaymentMethodCollectNotificationWorker(MembershipEntryNo, MembershipSetup, CommunitySetup, PayByLinkURL);
    end;

    local procedure AddMembershipPaymentMethodCollectNotificationWorker(MembershipEntryNo: Integer; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community"; PayByLinkURL: Text[2048])
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        CancelPendingNotification(MembershipEntryNo, MembershipNotification."Notification Trigger"::PAYMENT_METHOD_COLLECTION);
        if (not GetNotificationSetupByTrigger(CommunitySetup.Code, MembershipSetup.Code, MembershipNotification."Notification Trigger"::PAYMENT_METHOD_COLLECTION, NotificationSetup)) then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today();
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::PAYMENT_METHOD_COLLECTION;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification."Pay by Link URL" := PayByLinkURL;
        MembershipNotification.Insert();
    end;

    procedure AddMembershipAutoRenewalEnableNotification(MembershipEntryNo: Integer; MembershipCode: Code[20])
    var
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
    begin
        MembershipSetup.Get(MembershipCode);
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddMembershipAutoRenewalEnabledNotificationWorker(MembershipEntryNo, MembershipSetup, CommunitySetup);
    end;

    local procedure AddMembershipAutoRenewalEnabledNotificationWorker(MembershipEntryNo: Integer; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community")
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        CancelPendingNotification(MembershipEntryNo, MembershipNotification."Notification Trigger"::AUTORENEWAL_ENABLED);

        if (not ((MembershipSetup."Create AutoRenewal Enabl Notif") or (CommunitySetup."Create AutoRenewal Enabl Notif"))) then
            exit;

        if (not GetNotificationSetupByTrigger(CommunitySetup.Code, MembershipSetup.Code, MembershipNotification."Notification Trigger"::AUTORENEWAL_ENABLED, NotificationSetup)) then
            exit;

        //Skip notificaiton if there is an unprocessed welcome notificaiton
        MembershipNotification.Reset();
        MembershipNotification.SetCurrentKey("Membership Entry No.");
        MembershipNotification.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipNotification.SetFilter("Notification Trigger", '%1', MembershipNotification."Notification Trigger"::WELCOME);
        MembershipNotification.SetFilter("Notification Status", '=%1', MembershipNotification."Notification Status"::PENDING);
        if not MembershipNotification.IsEmpty then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today();
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::AUTORENEWAL_ENABLED;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification.Insert();
    end;

    procedure AddMembershipAutoRenewalDisabledNotification(MembershipEntryNo: Integer; MembershipCode: Code[20])
    var
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
    begin
        MembershipSetup.Get(MembershipCode);
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddMembershipAutoRenewalDisabledNotificationWorker(MembershipEntryNo, MembershipSetup, CommunitySetup);
    end;

    local procedure AddMembershipAutoRenewalDisabledNotificationWorker(MembershipEntryNo: Integer; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community")
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        CancelPendingNotification(MembershipEntryNo, MembershipNotification."Notification Trigger"::AUTORENEWAL_DISABLED);
        if (not ((MembershipSetup."Create AutoRenewal Enabl Notif") or (CommunitySetup."Create AutoRenewal Enabl Notif"))) then
            exit;

        if (not GetNotificationSetupByTrigger(CommunitySetup.Code, MembershipSetup.Code, MembershipNotification."Notification Trigger"::AUTORENEWAL_DISABLED, NotificationSetup)) then
            exit;

        //Skip notificaiton if there is an unprocessed welcome notificaiton
        MembershipNotification.Reset();
        MembershipNotification.SetCurrentKey("Membership Entry No.");
        MembershipNotification.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipNotification.SetFilter("Notification Trigger", '%1', MembershipNotification."Notification Trigger"::RENEWAL_FAILURE);
        MembershipNotification.SetFilter("Notification Status", '=%1', MembershipNotification."Notification Status"::PENDING);
        if not MembershipNotification.IsEmpty then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today();
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::AUTORENEWAL_DISABLED;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification.Insert();
    end;

    internal procedure AddTerminationRequestedNotification(MembershipEntryNo: Integer; MembershipCode: Code[20]; TerminateAtDate: Date; TerminationRequestedAt: DateTime)
    var
        MembershipSetup: Record "NPR MM Membership Setup";
        CommunitySetup: Record "NPR MM Member Community";
    begin
        MembershipSetup.Get(MembershipCode);
        CommunitySetup.Get(MembershipSetup."Community Code");

        AddTerminationRequestedNotificationWorker(MembershipEntryNo, MembershipSetup, CommunitySetup, TerminateAtDate, TerminationRequestedAt);
    end;

    local procedure AddTerminationRequestedNotificationWorker(MembershipEntryNo: Integer; MembershipSetup: Record "NPR MM Membership Setup"; CommunitySetup: Record "NPR MM Member Community"; TerminateAtDate: Date; TerminationRequestedAt: DateTime)
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        CancelPendingNotification(MembershipEntryNo, MembershipNotification."Notification Trigger"::TERMINATION_REQUESTED);

        if (not ((MembershipSetup."Create Termination Req. Notif") or (CommunitySetup."Create Termination Req. Notif"))) then
            exit;

        if (not GetNotificationSetupByTrigger(CommunitySetup.Code, MembershipSetup.Code, MembershipNotification."Notification Trigger"::TERMINATION_REQUESTED, NotificationSetup)) then
            exit;

        MembershipNotification.Reset();
        MembershipNotification.Init();
        MembershipNotification."Entry No." := 0;
        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := Today();
        MembershipNotification."Notification Trigger" := MembershipNotification."Notification Trigger"::TERMINATION_REQUESTED;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification."Terminate At" := TerminateAtDate;
        MembershipNotification."Termination Requested At" := TerminationRequestedAt;
        MembershipNotification.Insert();
    end;

    internal procedure GenerateNotificationToken() Token: Text[64]
    var
        n: Integer;
    begin

        Randomize();
#pragma warning disable AA0139
        Token := UpperCase(DelChr(Format(CreateGuid()), '=', '{}-'));
#pragma warning restore
        for n := StrLen(Token) to MaxStrLen(Token) do begin
            case Random(3) of
                1:
                    Token[n] := 3 * 16 + Random(10) - 1; // 3*16 = 48    -> '0'
                2:
                    Token[n] := 4 * 16 + Random(25);     // 4*16 = 64 +1 -> 'A'
                3:
                    Token[n] := 6 * 16 + Random(25);     // 6*16 = 96 +1 -> 'a'
            end;
        end;

    end;

    local procedure SendEmailUsingM2Engine(MemberNotificationEntry: Record "NPR MM Member Notific. Entry") ResponseMessage: Text;
    var
        MemberCommunicationSetup: Record "NPR MM Member Comm. Setup";
        TemplateData: Text;
        TemplateText: Text;
        IStream: InStream;
        RecRef: RecordRef;
        MessageBody: JsonToken;
        MessageResponse: JsonToken;
        TemplateNotDefinedLbl: Label 'The template for Notification Engine %1 has not been defined for %2 %3.';
        PlaceHolderLbl: Label '%1 - %2', Locked = true;
    begin

        case MemberNotificationEntry."Notification Trigger" OF
            MemberNotificationEntry."Notification Trigger"::RENEWAL:
                MemberCommunicationSetup.Get(MemberNotificationEntry."Membership Code", MemberCommunicationSetup."Message Type"::RENEW);
            MemberNotificationEntry."Notification Trigger"::WELCOME:
                MemberCommunicationSetup.Get(MemberNotificationEntry."Membership Code", MemberCommunicationSetup."Message Type"::WELCOME);
            MemberNotificationEntry."Notification Trigger"::WALLET_CREATE:
                MemberCommunicationSetup.Get(MemberNotificationEntry."Membership Code", MemberCommunicationSetup."Message Type"::MEMBERCARD);
            MemberNotificationEntry."Notification Trigger"::WALLET_UPDATE:
                MemberCommunicationSetup.Get(MemberNotificationEntry."Membership Code", MemberCommunicationSetup."Message Type"::MEMBERCARD);
            else
                MemberCommunicationSetup.Get(MemberNotificationEntry."Membership Code", MemberCommunicationSetup."Message Type"::WELCOME);
        end;

        MemberCommunicationSetup.CalcFields("Sender Template");
        if (not MemberCommunicationSetup."Sender Template".HasValue()) then
            exit(StrSubstNo(TemplateNotDefinedLbl, MemberCommunicationSetup."Notification Engine", MemberCommunicationSetup."Membership Code", MemberCommunicationSetup."Message Type"));

        RecRef.GetTable(MemberNotificationEntry);
        MemberCommunicationSetup."Sender Template".CreateInStream(IStream);
        while (not IStream.EOS()) do begin
            IStream.ReadText(TemplateText);
            TemplateData += AssignDataToPassTemplate(RecRef, TemplateText);
        end;

        MessageBody.ReadFrom(TemplateData);
        if (not MagentoApiPost_Membership('welcome-email', MessageBody, MessageResponse)) then begin
            ResponseMessage := CopyStr(StrSubstNo(PlaceHolderLbl, GetLastErrorText(), MessageBody), 1, MaxStrLen(ResponseMessage));
            exit(ResponseMessage);
        end;

        exit('');

    end;

    // False only when an NP Passes type could not get a link; the caller marks the entry FAILED.
    local procedure CreateNpPass(var MemberNotificationEntry: Record "NPR MM Member Notific. Entry"): Boolean
    var
        PassData: Text;
        RecRef: RecordRef;
        MemberNotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipSetup: Record "NPR MM Membership Setup";
        NPPassesFacade: Codeunit "NPR NP Passes Facade";
        NPPassesAdapter: Codeunit "NPR MM NP Passes Adapter";
        IStream: InStream;
        templateText: Text;
        NPPassesSetup: Record "NPR NP Passes Setup";
        MemberCard: Record "NPR MM Member Card";
        NpPassesNoCardLbl: Label 'NP Passes could not issue a wallet pass link: no active, permanent %1 was found for the member.', Comment = '%1 = Member Card table caption';
        NpPassesNotConfiguredLbl: Label 'NP Passes could not issue a wallet pass link: %1 is not enabled or has no %2.', Comment = '%1 = NP Passes Setup table caption, %2 = Base URL field caption';
        NpPassesNoSecretLbl: Label 'NP Passes could not issue a wallet pass link: no %1 is entered in %2.', Comment = '%1 = Signing Secret field caption, %2 = NP Passes Setup table caption';
    begin
        if (NPPassesAdapter.TryIssuePassLink(MemberNotificationEntry)) then
            exit(true);

        // A type with a layout handle never falls back to the legacy pass server, configured or not.
        if (MembershipSetup.Get(MemberNotificationEntry."Membership Code")) and (MembershipSetup."NP Passes Layout Handle" <> '') then begin
            case true of
                not NPPassesFacade.IsConfigured():
                    MemberNotificationEntry."Failed With Message" := CopyStr(StrSubstNo(NpPassesNotConfiguredLbl, NPPassesSetup.TableCaption(), NPPassesSetup.FieldCaption("Base URL")), 1, MaxStrLen(MemberNotificationEntry."Failed With Message"));
                not NPPassesFacade.HasSigningSecret():
                    MemberNotificationEntry."Failed With Message" := CopyStr(StrSubstNo(NpPassesNoSecretLbl, NPPassesSetup.FieldCaption("Signing Secret Key"), NPPassesSetup.TableCaption()), 1, MaxStrLen(MemberNotificationEntry."Failed With Message"));
                else
                    MemberNotificationEntry."Failed With Message" := CopyStr(StrSubstNo(NpPassesNoCardLbl, MemberCard.TableCaption()), 1, MaxStrLen(MemberNotificationEntry."Failed With Message"));
            end;
            exit(false);
        end;

        MemberNotificationSetup.Get(MemberNotificationEntry."Notification Code");
        if (not MemberNotificationSetup."Include NP Pass") then
            exit(true);

        RecRef.GetTable(MemberNotificationEntry);

        MemberNotificationSetup.CalcFields("PUT Passes Template");
        if (MemberNotificationSetup."PUT Passes Template".HasValue()) then begin
            MemberNotificationSetup."PUT Passes Template".CreateInStream(IStream);
            while (not IStream.EOS()) do begin
                IStream.ReadText(templateText);
                PassData += AssignDataToPassTemplate(RecRef, templateText);
            end;
        end else begin
            templateText := GetDefaultWalletTemplate();
            PassData += AssignDataToPassTemplate(RecRef, templateText);
        end;

        if (CreatePass(MemberNotificationEntry, PassData)) then begin
            SetPassUrl(MemberNotificationEntry);
        end else begin
            MemberNotificationEntry."Failed With Message" := CopyStr(GetLastErrorText(), 1, MaxStrLen(MemberNotificationEntry."Failed With Message"));
        end;

        exit(true); // legacy: notification is sent even if the pass failed
    end;

    local procedure CreatePass(var MemberNotificationEntry: Record "NPR MM Member Notific. Entry"; PassData: Text): Boolean
    var
        MemberNotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipRole: Record "NPR MM Membership Role";
        JSONResult: Text;
        FailReason: Text;
    begin

        MemberNotificationSetup.Get(MemberNotificationEntry."Notification Code");
        MembershipRole.Get(MemberNotificationEntry."Membership Entry No.", MemberNotificationEntry."Member Entry No.");

        if (MembershipRole."Wallet Pass Id" = '') then begin
#pragma warning disable AA0139
            MembershipRole."Wallet Pass Id" := UpperCase(DelChr(Format(CreateGuid()), '=', '{}-'));
#pragma warning restore
            MembershipRole.Modify();
        end;

        MemberNotificationEntry."Wallet Pass Id" := MembershipRole."Wallet Pass Id";

        if (NPPassServerInvokeApi('PUT', MemberNotificationSetup, MemberNotificationEntry."Wallet Pass Id", FailReason, PassData, JSONResult)) then
            exit(true);

        EmitMemberWalletTelemetry('PUT', MemberNotificationSetup, MemberNotificationEntry, FailReason);
        exit(false);
    end;

    local procedure SetPassUrl(var MemberNotificationEntry: Record "NPR MM Member Notific. Entry"): Boolean
    var
        MemberNotificationSetup: Record "NPR MM Member Notific. Setup";
        JSONResult: Text;
        FailReason: Text;
        JObject: JsonObject;
    begin

        if (not MemberNotificationSetup.Get(MemberNotificationEntry."Notification Code")) then
            exit(false);

        if (not (NPPassServerInvokeApi('GET', MemberNotificationSetup, MemberNotificationEntry."Wallet Pass Id", FailReason, '', JSONResult))) then begin
            EmitMemberWalletTelemetry('GET', MemberNotificationSetup, MemberNotificationEntry, FailReason);
            exit(false);
        end;

        if (JSONResult = '') then begin
            EmitMemberWalletTelemetry('GET', MemberNotificationSetup, MemberNotificationEntry, 'Empty result set from pass-server.');
            exit(false);
        end;

        JObject.ReadFrom(JSONResult);
        MemberNotificationEntry."Wallet Pass Default URL" := CopyStr(GetStringValue(JObject, 'public_url.default'), 1, MaxStrLen(MemberNotificationEntry."Wallet Pass Default URL"));
        MemberNotificationEntry."Wallet Pass Andriod URL" := CopyStr(GetStringValue(JObject, 'public_url.android'), 1, MaxStrLen(MemberNotificationEntry."Wallet Pass Andriod URL"));
        MemberNotificationEntry."Wallet Pass Landing URL" := CopyStr(GetStringValue(JObject, 'public_url.landing'), 1, MaxStrLen(MemberNotificationEntry."Wallet Pass Landing URL"));

        exit(true);
    end;

    local procedure GetStringValue(JObject: JsonObject; "Key": Text): Text
    var
        JToken: JsonToken;
        TokenStringValue: Text;
    begin
        if (not JObject.SelectToken(Key, JToken)) then
            exit('');

        TokenStringValue := JToken.AsValue().AsText();
        exit(TokenStringValue);
    end;

    internal procedure AssignDataToPassTemplate(var RecRef: RecordRef; Line: Text) NewLine: Text
    var
        FieldRef: FieldRef;
        EndPos: Integer;
        FieldNumber: Integer;
        i: Integer;
        OptionInt: Integer;
        StartPos: Integer;
        OptionCaption: Text[1024];
        StartSeparator: Text[10];
        EndSeparator: Text[10];
        SeparatorLength: Integer;
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberEntryNo: Integer;
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        B64Image: Text;
        OptionAsText: Text;
    begin
        StartSeparator := '{[';
        EndSeparator := ']}';
        SeparatorLength := StrLen(StartSeparator);

        NewLine := Line;
        while (StrPos(NewLine, StartSeparator) > 0) do begin
            StartPos := StrPos(NewLine, StartSeparator);
            EndPos := StrPos(NewLine, EndSeparator);

            Evaluate(FieldNumber, CopyStr(NewLine, StartPos + SeparatorLength, EndPos - StartPos - SeparatorLength));
            if (RecRef.FieldExist(FieldNumber)) then begin

                FieldRef := RecRef.Field(FieldNumber);
                if (UpperCase(Format(FieldRef.Class)) = 'FLOWFIELD') then
                    FieldRef.CalcField();

                NewLine := DelStr(NewLine, StartPos, EndPos - StartPos + SeparatorLength);

                if (UpperCase(Format(Format(FieldRef.Type)))) = 'OPTION' then begin

                    OptionAsText := '';
                    if (StrPos(UpperCase(FieldRef.OptionCaption), UpperCase(Format(FieldRef.Value))) > 0) then
                        OptionAsText := UpperCase(FieldRef.OptionCaption);

                    if (StrPos(UpperCase(FieldRef.OptionMembers), UpperCase(Format(FieldRef.Value))) > 0) then
                        OptionAsText := UpperCase(FieldRef.OptionMembers);

                    if (OptionAsText <> '') then begin

                        if (OptionAsText[1] = ',') then OptionInt := 2 else OptionInt := 1;
                        while StrPos(SelectStr(OptionInt, OptionAsText), UpperCase(Format(FieldRef.Value))) = 0 do
                            OptionInt += 1;
                        OptionInt -= 1;

                    end else begin

                        if (not Evaluate(OptionInt, Format(FieldRef.Value, 0, 9), 9)) then
                            OptionInt := 0;
                    end;

                    OptionCaption := Format(FieldRef.OptionCaption);
                    for i := 1 to OptionInt do
                        OptionCaption := DelStr(OptionCaption, 1, StrPos(OptionCaption, ','));
                    if (StrPos(OptionCaption, ',') <> 0) then
                        OptionCaption := DelStr(OptionCaption, StrPos(OptionCaption, ','));

                    NewLine := InsStr(NewLine, OptionCaption, StartPos);

                end else begin
                    NewLine := InsStr(NewLine, DelChr(Format(FieldRef.Value, 0, 9), '<=>', '"'), StartPos);
                end;
            end else
                case FieldNumber of
                    -100: // thumbnail
                        begin
                            FieldRef := RecRef.Field(MemberNotificationEntry.FieldNo("Member Entry No."));
                            MemberEntryNo := FieldRef.Value;

                            NewLine := DelStr(NewLine, StartPos, EndPos - StartPos + SeparatorLength);
                            if (not MembershipManagement.GetMemberImage(MemberEntryNo, B64Image)) then
                                B64Image := '';
                            NewLine := InsStr(NewLine, B64Image, StartPos);
                        end;
                    else
                        Error(BAD_REFERENCE, FieldNumber, Line);
                end;
            Line := NewLine;
        end;

        exit(NewLine);
    end;

    internal procedure GetDefaultWalletTemplate() template: Text
    var
        CRLF: Text[2];
    begin

        // template := '{"data":{"expiration_date": "{[161]}","member": {"name": "{[123]}","email": "{[110]}"},"membership": {"type": "{[156]}","valid_from": "{[153]}","valid_to": "{[154]}","barcode": {"alt_text": "{[160]}","value": "{[160]}"}}}}';
        CRLF[1] := 13;
        CRLF[2] := 10;
        template :=
        '{"data":{' + CRLF +
            '"expiration_date": "{[161]}T23:59:59+01:00",' + CRLF +
            '"member": {' + CRLF +
            '    "name": "{[123]}",' + CRLF +
            '    "email": "{[110]}"' + CRLF +
            '},' + CRLF +
            '"membership": {' + CRLF +
            '    "type": "{[156]}",' + CRLF +
            '    "valid_from": "{[153]}",' + CRLF +
            '    "valid_to": "{[154]}",' + CRLF +
            '    "points": "{[170]}",' + CRLF +
            '    "barcode": {' + CRLF +
            '        "alt_text": "{[160]}",' + CRLF +
            '        "value": "{[160]}"' + CRLF +
            '    }' + CRLF +
            '},' + CRLF +
            '"images": [' + CRLF +
            '    {' + CRLF +
            '        "type": "thumbnail",' + CRLF +
            '        "content": "{[-100]}"' + CRLF +
            '    }' + CRLF +
            ']' + CRLF +
            '}}';

        exit(template);
    end;

    local procedure RequestMagentoPasswordUrl(CustomerNo: Code[20]; ContactNo: Code[20]; EmailAddress: Text[200]; var ResponseUrl: Text[200]; var ReasonText: Text[250]): Boolean
    var
        Customer: Record Customer;
        Contact: Record Contact;
        MessageText: Text;
        Body: JsonToken;
        Response: JsonToken;
        ResponseText: Text;
        Request1Lbl: Label '{"id":"%1","storecode":"%2"}', Locked = true;
        Request2Lbl: Label '{"account": {"email":"%1", "accounts":[%2]}}', Locked = true;
    begin

        if (not Customer.Get(CustomerNo)) then
            exit;

        if (not Contact.Get(ContactNo)) then
            exit;

        if (not Contact."NPR Magento Contact") then
            exit;

        MessageText := StrSubstNo(Request1Lbl, ContactNo, Customer."NPR Magento Store Code");
        Body.ReadFrom(StrSubstNo(Request2Lbl, EmailAddress, MessageText));

        if (not MagentoApiPost_b2b_customer('password-reset-link', Body, Response)) then begin
            ReasonText := CopyStr(GetLastErrorText, 1, MaxStrLen(ReasonText));
            exit;
        end;

        if (not GetMagentoMessageUrl(Response, ResponseText)) then begin
            ReasonText := CopyStr(GetLastErrorText, 1, MaxStrLen(ReasonText));
            exit;
        end;

        ResponseUrl := CopyStr(ResponseText, 1, MaxStrLen(ResponseUrl));
        exit(true);
    end;

    [TryFunction]
    local procedure GetMagentoMessageUrl(Json: JsonToken; var Url: Text)
    var
        JToken: JsonToken;
    begin

        Url := '';
        if Json.SelectToken('messages.success[0].message', JToken) then
            Url := JToken.AsValue().AsText();
    end;

    internal procedure MagentoApiPost(ApiUrl: Text; Method: Text; var Body: JsonToken; var Result: JsonToken)
    var
        MagentoSetup: Record "NPR Magento Setup";
        WebClient: HttpClient;
        HttpRequestHeader: HttpHeaders;
        HttpContentHeader: HttpHeaders;
        Content: HttpContent;
        WebResponse: HttpResponseMessage;
        ResponseText: Text;
        BodyText: Text;
        ContentTypeLabel: Label 'Content-Type', Locked = true;
        ContentTypeValueLabel: Label 'naviconnect/json', Locked = true;
        AuthorizationLabel: Label 'Authorization', Locked = true;
        BasicAuthLbl: Label 'Basic %1', Locked = true;
    begin
        if (Method = '') then
            exit;
        MagentoSetup.Get();
        ResponseText := '{}';

        Body.WriteTo(BodyText);
        Content.WriteFrom(BodyText);
        Content.GetHeaders(HttpContentHeader);
        SetHttpHeaderValue(HttpContentHeader, ContentTypeLabel, ContentTypeValueLabel);

        HttpRequestHeader := WebClient.DefaultRequestHeaders();
        if (MagentoSetup."Api Authorization" <> '') then
            SetHttpHeaderValue(HttpRequestHeader, AuthorizationLabel, MagentoSetup."Api Authorization");

        if (MagentoSetup."Api Authorization" = '') then
            SetHttpHeaderValue(HttpRequestHeader, AuthorizationLabel, StrSubstNo(BasicAuthLbl, MagentoSetup.GetBasicAuthInfo()));

        WebClient.Timeout := 1000 * 60;
        WebClient.Post(ApiUrl + Method, Content, WebResponse);
        if (WebResponse.IsSuccessStatusCode()) then begin
            if WebResponse.Content.ReadAs(ResponseText) then
                Result.ReadFrom(ResponseText);
            exit;
        end;

        Error('%1 - %2', WebResponse.HttpStatusCode, WebResponse.ReasonPhrase);
    end;

    local procedure SetHttpHeaderValue(var Headers: HttpHeaders; HeaderName: Text; HeaderValue: Text);
    begin
        if Headers.Contains(HeaderName) then
            Headers.Remove(HeaderName);
        Headers.Add(HeaderName, HeaderValue);
    end;

    [TryFunction]
    internal procedure MagentoApiPost_b2b_customer(Method: Text; var Body: JsonToken; var Result: JsonToken)
    var
        MagentoSetup: Record "NPR Magento Setup";
        ApiUrl: Text;
    begin

        MagentoSetup.Get();
        MagentoSetup.TestField("Api Url");
        if (MagentoSetup."Api Url"[StrLen(MagentoSetup."Api Url")] <> '/') then
            MagentoSetup."Api Url" += '/';

        if (CopyStr(MagentoSetup."Api Url", StrLen(MagentoSetup."Api Url") - (StrLen('naviconnect/')) + 1) = 'naviconnect/') then
            ApiUrl := CopyStr(MagentoSetup."Api Url", 1, StrLen(MagentoSetup."Api Url") - (StrLen('naviconnect/'))) + 'b2b_customer/';

        MagentoApiPost(ApiUrl, Method, Body, Result)

    end;

    [TryFunction]
    internal procedure MagentoApiPost_Membership(Method: Text; var Body: JsonToken; var Result: JsonToken)
    var
        MagentoSetup: Record "NPR Magento Setup";
        ApiUrl: Text;
        ApiLbl: Label '%1membership/', Locked = true;
    begin

        MagentoSetup.Get();
        MagentoSetup.TestField("Api Url");
        if (MagentoSetup."Api Url"[STRLEN(MagentoSetup."Api Url")] <> '/') then
            MagentoSetup."Api Url" += '/';

        ApiUrl := StrSubstNo(ApiLbl, MagentoSetup."Api Url");

        MagentoApiPost(ApiUrl, Method, Body, Result)

    end;

    internal procedure GetDefaultM2WelcomeEmailTemplate() Template: Text;
    var
        CRLF: Text[2];
    begin

        CRLF[1] := 13;
        CRLF[2] := 10;
        Template :=
        '{' + CRLF +
          ' "membership": {' + CRLF +
          '   "information": "FieldNumbers are based on table 6060139 - NPR MM Member Notification Entry.",' + CRLF +
          '   "membership_number": "{[101]}",' + CRLF +
          '   "member_number": "{[100]}",' + CRLF +
          '   "contact_number": "{[106]}",' + CRLF +
          '   "email": "{[110]}",' + CRLF +
          '   "store_code": "default",' + CRLF +
          '   "item_number": "{[152]}"' + CRLF +
          ' }' + CRLF +
        '}';

    end;

    internal procedure CreateUpdateWalletNotification_Membership(MembershipEntryNo: Integer) EntryNo: Integer
    var
        MembershipRole: Record "NPR MM Membership Role";
        MemberCard: Record "NPR MM Member Card";
    begin
        MembershipRole.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        if (not MembershipRole.FindSet()) then
            exit(0);
        repeat
            MemberCard.SetCurrentKey("Membership Entry No.", "Member Entry No.");
            MemberCard.SetFilter("Membership Entry No.", '=%1', MembershipRole."Membership Entry No.");
            MemberCard.SetFilter("Member Entry No.", '=%1', MembershipRole."Member Entry No.");
            MemberCard.SetFilter(Blocked, '=%1', false);
            MemberCard.Setfilter("Card Is Temporary", '=%1', false);
            MemberCard.SetFilter("Valid Until", '>=%1', Today());
            if (MemberCard.FindLast()) then
                CreateUpdateWalletNotification(MembershipRole."Membership Entry No.", MembershipRole."Member Entry No.", MemberCard."Entry No.", Today());

        until (MembershipRole.Next() = 0);
    end;

    internal procedure CreateUpdateWalletNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; MemberCardEntryNo: Integer; DateToSendNotification: Date) EntryNo: Integer
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        exit(CreateWalletNotification(MembershipEntryNo, MemberEntryNo, MemberCardEntryNo, NotificationSetup.Type::WALLET_UPDATE, MembershipNotification."Notification Method Source"::MEMBER, DateToSendNotification));
    end;

    internal procedure CreateWalletSendNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; MemberCardEntryNo: Integer; DateToSendNotification: Date) EntryNo: Integer
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
    begin
        exit(CreateWalletNotification(MembershipEntryNo, MemberEntryNo, MemberCardEntryNo, NotificationSetup.Type::WALLET_CREATE, MembershipNotification."Notification Method Source"::MEMBER, DateToSendNotification));
    end;

    /// <summary>
    /// Sends the wallet link to a member without a pass, or updates the pass of a member who has one. NP Passes types
    /// decide by the member's cards (NP Passes Link Sent At); legacy types by the role's Wallet Pass Id.
    /// </summary>
    internal procedure CreateWalletSendOrUpdateNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; DateToSendNotification: Date): Integer
    var
        MembershipRole: Record "NPR MM Membership Role";
        NPPassesAdapter: Codeunit "NPR MM NP Passes Adapter";
        HasPass: Boolean;
    begin
        if (NPPassesAdapter.UsesNPPasses(MembershipEntryNo)) then
            HasPass := NPPassesAdapter.HasNPPass(MembershipEntryNo, MemberEntryNo)
        else
            if (MembershipRole.Get(MembershipEntryNo, MemberEntryNo)) then
                HasPass := MembershipRole."Wallet Pass Id" <> '';

        if (HasPass) then
            exit(CreateUpdateWalletNotification(MembershipEntryNo, MemberEntryNo, 0, DateToSendNotification));
        exit(CreateWalletSendNotification(MembershipEntryNo, MemberEntryNo, 0, DateToSendNotification));
    end;

    internal procedure CreateWalletWithoutSendingNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; MemberCardEntryNo: Integer; DateToSendNotification: Date) EntryNo: Integer
    var
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipRole: Record "NPR MM Membership Role";
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberCard: Record "NPR MM Member Card";
        NPPassesAdapter: Codeunit "NPR MM NP Passes Adapter";
        NotificationTriggerType: Enum "NPR MM NotificationTrigger";
    begin

        NotificationTriggerType := NotificationSetup.Type::WALLET_CREATE;

        if (NPPassesAdapter.UsesNPPasses(MembershipEntryNo)) then begin
            // The requested card decides: a replacement card or a legacy holder's card has no link yet.
            if (MemberCard.Get(MemberCardEntryNo)) then begin
                if (MemberCard."NP Passes Link Sent At" <> 0DT) then
                    NotificationTriggerType := NotificationSetup.Type::WALLET_UPDATE;
            end else
                if (NPPassesAdapter.HasNPPass(MembershipEntryNo, MemberEntryNo)) then
                    NotificationTriggerType := NotificationSetup.Type::WALLET_UPDATE;
        end else
            if (MembershipRole.Get(MembershipEntryNo, MemberEntryNo)) then
                if (MembershipRole."Wallet Pass Id" <> '') then
                    NotificationTriggerType := NotificationSetup.Type::WALLET_UPDATE;

        exit(CreateWalletNotification(MembershipEntryNo, MemberEntryNo, MemberCardEntryNo, NotificationTriggerType, MembershipNotification."Notification Method Source"::EXTERNAL, DateToSendNotification));

    end;

    local procedure CreateWalletNotification(MembershipEntryNo: Integer; MemberEntryNo: Integer; MemberCardEntryNo: Integer; NotificationTriggerType: Enum "NPR MM NotificationTrigger"; NotificationSource: Option; DateToSendNotification: Date): Integer
    var
        Membership: Record "NPR MM Membership";
        MembershipSetup: Record "NPR MM Membership Setup";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberCard: Record "NPR MM Member Card";
        NPPassesFacade: Codeunit "NPR NP Passes Facade";
        NPPassesAdapter: Codeunit "NPR MM NP Passes Adapter";
    begin

        if (not Membership.Get(MembershipEntryNo)) then
            exit(0);

        if (not MembershipSetup.Get(Membership."Membership Code")) then
            exit(0);

        if (not MembershipSetup."Enable NP Pass Integration") then
            exit(0);

        // NP Passes types: updates go out as the webhook, not as a notification entry.
        if (NotificationTriggerType = NotificationTriggerType::WALLET_UPDATE) and (MembershipSetup."NP Passes Layout Handle" <> '') then
            if (NPPassesFacade.IsConfigured()) then begin
                case true of
                    (MemberCardEntryNo <> 0) and MemberCard.Get(MemberCardEntryNo):
                        NPPassesAdapter.NotifyCard(MemberCard);
                    (MemberEntryNo <> 0):
                        NPPassesAdapter.NotifyRole(MembershipEntryNo, MemberEntryNo);
                    else
                        NPPassesAdapter.NotifyMembership(MembershipEntryNo);
                end;
                exit(0);
            end;

        NotificationSetup.SetFilter(Type, '=%1', NotificationTriggerType);
        if (NotificationSetup.IsEmpty()) then
            exit(0);

        NotificationSetup.SetFilter("Membership Code", '=%1', Membership."Membership Code");
        if (NotificationSetup.IsEmpty()) then begin
            NotificationSetup.Reset();
            NotificationSetup.SetFilter(Type, '=%1', NotificationTriggerType);
            NotificationSetup.SetFilter("Community Code", '=%1', Membership."Community Code");
            if (NotificationSetup.IsEmpty()) then
                exit(0);
        end;

        NotificationSetup.FindFirst();

        if (DateToSendNotification = 0D) then
            DateToSendNotification := Today();

        MembershipNotification.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipNotification.SetFilter("Member Card Entry No.", '=%1', MemberCardEntryNo);
        MembershipNotification.SetFilter("Member Entry No.", '=%1', MemberEntryNo);
        MembershipNotification.SetFilter("Notification Code", '=%1', NotificationSetup.Code);
        MembershipNotification.SetFilter("Notification Status", '=%1', MembershipNotification."Notification Status"::PENDING);
        MembershipNotification.SetFilter("Notification Trigger", '=%1', NotificationTriggerType);
        MembershipNotification.SetFilter("Date To Notify", '=%1', DateToSendNotification);
        if (MembershipNotification.FindFirst()) then
            exit(MembershipNotification."Entry No.");

        MembershipNotification."Membership Entry No." := MembershipEntryNo;
        MembershipNotification."Member Card Entry No." := MemberCardEntryNo;
        MembershipNotification."Member Entry No." := MemberEntryNo;
        MembershipNotification."Notification Code" := NotificationSetup.Code;
        MembershipNotification."Date To Notify" := DateToSendNotification;
        MembershipNotification."Notification Status" := MembershipNotification."Notification Status"::PENDING;
        MembershipNotification."Notification Trigger" := NotificationTriggerType;
        MembershipNotification."Template Filter Value" := NotificationSetup."Template Filter Value";
        MembershipNotification."Target Member Role" := NotificationSetup."Target Member Role";
        MembershipNotification."Processing Method" := NotificationSetup."Processing Method";
        MembershipNotification."Include NP Pass" := true;

        MembershipNotification."Notification Method Source" := NotificationSource;

        MembershipNotification.Insert();

        exit(MembershipNotification."Entry No.");
    end;

    [TryFunction]
    [Obsolete('Send Notification On Sale setting removed. It spawned background sessions on every sale, spamming the NST and killing cache performance.', '2026-03-22')]
    internal procedure SendInlineNotifications()
    begin
    end;

    [Obsolete('Remove after POS Scenario is removed', '2024-03-28')]
    [EventSubscriber(ObjectType::Table, Database::"NPR POS Sales Workflow Step", 'OnBeforeInsertEvent', '', true, true)]
    local procedure OnBeforeInsertWorkflowStep(var Rec: Record "NPR POS Sales Workflow Step"; RunTrigger: Boolean)
    begin
        if (Rec."Subscriber Codeunit ID" <> CurrCodeunitId()) then
            exit;
        if (Rec."Subscriber Function" <> 'SendMemberNotificationOnSales') then
            exit;

        Rec.Description := INLINE_NOTIFICATION;
        Rec."Sequence No." := 101;
        Rec.Enabled := false;
    end;

    [Obsolete('Remove after POS Scenario is removed', '2024-03-28')]
    local procedure CurrCodeunitId(): Integer
    begin
        exit(CODEUNIT::"NPR MM Member Notification");
    end;

    local procedure EmitMemberWalletTelemetry(HttpVerb: Text; MemberNotificationSetup: Record "NPR MM Member Notific. Setup"; MemberNotificationEntry: Record "NPR MM Member Notific. Entry"; FailReason: Text)
    var
        CustomDimensions: Dictionary of [Text, Text];
        ActiveSession: Record "Active Session";
        Url: Text;
        UrlLbl: Label '%1%2?sync=%3', Locked = true;
    begin
        Url := StrSubstNo(UrlLbl, MemberNotificationSetup."NP Pass Server Base URL",
                    StrSubstNo(MemberNotificationSetup."Passes API", MemberNotificationSetup."Pass Type Code", MemberNotificationEntry."Wallet Pass Id"),
                    Format(MemberNotificationSetup."Pass Notification Method", 0, 9));

        CustomDimensions.Add('NPR_Server', ActiveSession."Server Computer Name");
        CustomDimensions.Add('NPR_Instance', ActiveSession."Server Instance Name");
        CustomDimensions.Add('NPR_TenantId', TenantId());
        CustomDimensions.Add('NPR_CompanyName', CompanyName());

        CustomDimensions.Add('NPR_EntryNumber', Format(MemberNotificationEntry."Notification Entry No.", 0, 9));
        CustomDimensions.Add('NPR_WalletPassId', MemberNotificationEntry."Wallet Pass Id");
        CustomDimensions.Add('NPR_Membership', MemberNotificationEntry."External Membership No.");
        CustomDimensions.Add('NPR_Member', MemberNotificationEntry."External Member No.");
        CustomDimensions.Add('NPR_MemberCard', MemberNotificationEntry."External Member Card No.");
        CustomDimensions.Add('NPR_Method', Format(MemberNotificationEntry."Notification Method", 0, 9));
        CustomDimensions.Add('NPR_NotificationCode', MemberNotificationEntry."Notification Code");

        CustomDimensions.Add('NPR_Wallet', 'true');
        CustomDimensions.Add('NPR_HttpVerb', HttpVerb);
        CustomDimensions.Add('NPR_Endpoint', Url);

        Session.LogMessage('NPR_MemberNotification', FailReason, Verbosity::Error, DataClassification::SystemMetadata, TelemetryScope::All, CustomDimensions);
    end;

    local procedure EmitMemberNotificationTelemetry(MemberNotificationEntry: Record "NPR MM Member Notific. Entry"; FailReason: Text)
    var
        CustomDimensions: Dictionary of [Text, Text];
        ActiveSession: Record "Active Session";
    begin
        CustomDimensions.Add('NPR_Server', ActiveSession."Server Computer Name");
        CustomDimensions.Add('NPR_Instance', ActiveSession."Server Instance Name");
        CustomDimensions.Add('NPR_TenantId', TenantId());
        CustomDimensions.Add('NPR_CompanyName', CompanyName());

        CustomDimensions.Add('NPR_EntryNumber', Format(MemberNotificationEntry."Notification Entry No.", 0, 9));
        CustomDimensions.Add('NPR_WalletPassId', MemberNotificationEntry."Wallet Pass Id");
        CustomDimensions.Add('NPR_Membership', MemberNotificationEntry."External Membership No.");
        CustomDimensions.Add('NPR_Member', MemberNotificationEntry."External Member No.");
        CustomDimensions.Add('NPR_MemberCard', MemberNotificationEntry."External Member Card No.");
        CustomDimensions.Add('NPR_Method', Format(MemberNotificationEntry."Notification Method", 0, 9));
        CustomDimensions.Add('NPR_NotificationCode', MemberNotificationEntry."Notification Code");

        Session.LogMessage('NPR_MemberNotification', FailReason, Verbosity::Error, DataClassification::SystemMetadata, TelemetryScope::All, CustomDimensions);
    end;

    [Obsolete('Send Notification On Sale setting removed. It spawned background sessions on every sale, spamming the NST and killing cache performance.', '2026-03-22')]
    procedure SendMemberNotification()
    begin
    end;

    [TryFunction]
    internal procedure NPPassServerInvokeApi(RequestMethod: Code[10]; MemberNotificationSetup: Record "NPR MM Member Notific. Setup"; PassID: Text; var ReasonText: Text; JSONIn: Text; var JSONOut: Text)
    var
        Client: HttpClient;
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
        RequestHeaders: HttpHeaders;
        Response: HttpResponseMessage;
        AcceptTok: Label 'Accept', Locked = true;
        ContentTypeTxt: Label 'application/json', Locked = true;
        AuthorizationTok: Label 'Authorization', Locked = true;
        ContentTypeTok: Label 'Content-Type', Locked = true;
        UserAgentTxt: Label 'NP Dynamics Retail / Dynamics 365 Business Central', Locked = true;
        ConnectErrorTxt: Label 'NP Pass Service connection error. (HTTP Reason Code: %1)';
        UserAgentTok: Label 'User-Agent', Locked = true;
        RequestOk: Boolean;
        Url: Text;
        UrlLbl: Label '%1%2?sync=%3', Locked = true;
        BearerLbl: Label 'Bearer %1', Locked = true;
    begin

        ReasonText := '';
        JSONOut := '';
        ClearLastError();

        Url := StrSubstNo(UrlLbl, MemberNotificationSetup."NP Pass Server Base URL",
                                           StrSubstNo(MemberNotificationSetup."Passes API", MemberNotificationSetup."Pass Type Code", PassID),
                                           Format(MemberNotificationSetup."Pass Notification Method", 0, 9));

        Content.WriteFrom(JSONIn);
        Content.GetHeaders(ContentHeaders);
        if (ContentHeaders.Contains(ContentTypeTok)) then
            ContentHeaders.Remove(ContentTypeTok);
        ContentHeaders.Add(ContentTypeTok, ContentTypeTxt);

        RequestHeaders := Client.DefaultRequestHeaders();
        RequestHeaders.Clear();
        RequestHeaders.Add(UserAgentTok, UserAgentTxt);
        RequestHeaders.Add(AcceptTok, ContentTypeTxt);
        RequestHeaders.Add(AuthorizationTok, StrSubstNo(BearerLbl, MemberNotificationSetup."Pass Token"));

        Client.Timeout := 10000;
        if (RequestMethod = 'PUT') then
            RequestOk := Client.Put(Url, Content, Response);

        if (RequestMethod = 'GET') then
            RequestOk := Client.Get(Url, Response);

        if (RequestOk) then begin
            if (Response.IsSuccessStatusCode()) then begin
                Response.Content.ReadAs(JSONOut);
                exit;
            end;

            if (Response.Content.ReadAs(ReasonText)) then
                Error(ReasonText);

            ReasonText := StrSubstNo(ConnectErrorTxt, Response.HttpStatusCode());
            Error(ReasonText);
        end;

        ReasonText := GetLastErrorText();
        Error(ReasonText);
    end;

    internal procedure SetJobQueueEntry(Create: Boolean)
    var
        JobQueueEntry: Record "Job Queue Entry";
        JobQueueMgt: Codeunit "NPR Job Queue Management";
        JobQueueDescriptionLbl: Label 'Member Notifications - AutoCreated';
    begin
        if Create then begin
            JobQueueMgt.SetProtected(true);
            JobQueueMgt.InitRecurringJobQueueEntry(
                JobQueueEntry."Object Type to Run"::Codeunit, CurrCodeunitId(), '', JobQueueDescriptionLbl, CurrentDateTime(), 1, '', JobQueueEntry);
            JobQueueMgt.StartJobQueueEntry(JobQueueEntry);
        end else
            JobQueueMgt.CancelNpManagedJobs(JobQueueEntry."Object Type to Run"::Codeunit, CurrCodeunitId());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Job Queue Management", 'OnRefreshNPRJobQueueList', '', false, false)]
    local procedure RefreshJobQueueEntry()
    var
        MMMemberNotificSetup: Record "NPR MM Member Notific. Setup";
    begin
        if MMMemberNotificSetup.IsEmpty() then
            exit;
        SetJobQueueEntry(true);
    end;

    [IntegrationEvent(false, false)]
    local procedure OnAfterMemberNotificationEntryInsert(var MemberNotificationEntryBuffer: Record "NPR MMMemberNotificEntryBuf")
    begin
    end;
}
