codeunit 85596 "NPR MM CF Signup Link Tests"
{
    Access = Internal;
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _SetupCodeTok: Label 'CFLINKTEST', Locked = true;
        _WorkerBaseUrlTok: Label 'https://member-signup.npretail-prelive.app', Locked = true;
        _QueueNameTok: Label 'test-slug', Locked = true;
        _DataSubjectIdTok: Label '59C202B21F6A41AFBEC569D7DBDC8A2E', Locked = true;
        _ShortCodeTok: Label 'AbCdEfGhIjKlMnOp', Locked = true;
        _ApiKeySecretNameTok: Label 'MM-CFSignUp-ApiKey', Locked = true;
        _ForeignUrlTok: Label 'https://attacker.example.com/s/AbCdEfGhIjKlMnOp', Locked = true;
        _WelcomeSetupCodeTok: Label 'CFWELCOME', Locked = true;
        _SetupTemplateTok: Label 'WELCOME-FROM-SETUP', Locked = true;
        _LegacyEmailTemplateTok: Label 'LEGACYWLC', Locked = true;
        _NPEmailTemplateTok: Label 'NPEMAIL-WELCOME-0001', Locked = true;
        _UpgSignupTok: Label 'UPGSIGNUP', Locked = true;
        _UpgOtherTok: Label 'UPGOTHER', Locked = true;
        _WorkerErrorTok: Label 'Tenant or company does not match the instance', Locked = true;
        _ImageTokenSecretNameTok: Label 'MM-CFSignUpImage-Token', Locked = true;
        _WebpDataUrlTok: Label 'data:image/webp;base64,UklGRh4AAABXRUJQVlA4TBEAAAAvAAAAAAfQ//73v/+BiOh/AAA=', Locked = true;
        _HeicDataUrlTok: Label 'data:image/heic;base64,AAAAGGZ0eXBoZWljAAAAAG1pZjFoZWlj', Locked = true;
        _PngDataUrlTok: Label 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', Locked = true;
        _NoLinkErrTok: Label 'did not return a signup link', Locked = true;
        _SmsTemplateTok: Label 'CFLINKSMS', Locked = true;
        _SmsPhoneNoTok: Label '+4571717171', Locked = true;
        _CapturedPath: Text;
        _CapturedImageDeletePath: Text;
        _ResponseStatusCode: Integer;
        _ResponseBody: Text;
        _ImageBody: Text;
        _WasMemberMediaInCloudflare: Boolean;

    [Test]
    procedure RegistrationBodyCarriesPrefill()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        RequestJson: JsonObject;
    begin
        Initialize();
        AzureRegistrationSetup.Get(_SetupCodeTok);
        CreateNotificationEntry(MemberNotificationEntry);

        RequestJson := CFMemberRegistration.BuildSignupRequestBody(AzureRegistrationSetup, MemberNotificationEntry);

        _Assert.AreEqual(_QueueNameTok, GetText(RequestJson, 'queueName'), 'queueName must be the setup partition key.');
        _Assert.AreEqual(_DataSubjectIdTok, GetText(RequestJson, 'dataSubjectId'), 'dataSubjectId must be the entry data subject id.');
        _Assert.AreEqual(CompanyName(), GetText(RequestJson, 'companyName'), 'companyName must be the current company.');
        _Assert.AreEqual('Anna', GetText(RequestJson, 'prefill.firstName'), 'prefill.firstName must be the member first name.');
        _Assert.AreEqual('Hansen', GetText(RequestJson, 'prefill.lastName'), 'prefill.lastName must be the member last name.');
        _Assert.AreEqual('anna@example.com', GetText(RequestJson, 'prefill.email'), 'prefill.email must be the member e-mail address.');
        _Assert.AreEqual('+4512345678', GetText(RequestJson, 'prefill.phoneNumber'), 'prefill.phoneNumber must be the member phone number.');
        _Assert.AreEqual('Bredgade 10, 2.tv', GetText(RequestJson, 'prefill.address'), 'prefill.address must be the member street address, not the entry notification address.');
        _Assert.AreEqual('1260', GetText(RequestJson, 'prefill.postalCode'), 'prefill.postalCode must be the member current post code, not the entry snapshot.');
        _Assert.AreEqual('Copenhagen', GetText(RequestJson, 'prefill.city'), 'prefill.city must be the member current city, not the entry snapshot.');
        _Assert.AreEqual('DK', GetText(RequestJson, 'prefill.country'), 'prefill.country must be the member country code.');
        _Assert.AreEqual('1985-06-15', GetText(RequestJson, 'prefill.birthdate'), 'prefill.birthdate must be the member birthday in ISO 8601 format.');
        _Assert.IsFalse(HasKey(RequestJson, 'prefill', 'tos'), 'prefill must not carry a terms of service url; the signup app takes it from the instance config.');
    end;

    [Test]
    procedure RegistrationBodyFallsBackToEntryWithoutMember()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        RequestJson: JsonObject;
    begin
        Initialize();
        AzureRegistrationSetup.Get(_SetupCodeTok);
        CreateNotificationEntry(MemberNotificationEntry);
        MemberNotificationEntry."Member Entry No." := 0;

        RequestJson := CFMemberRegistration.BuildSignupRequestBody(AzureRegistrationSetup, MemberNotificationEntry);

        _Assert.AreEqual('Anna', GetText(RequestJson, 'prefill.firstName'), 'Without a member the prefill must fall back to the entry first name.');
        _Assert.AreEqual('8000', GetText(RequestJson, 'prefill.postalCode'), 'Without a member the prefill must fall back to the entry post code.');
        _Assert.AreEqual('Aarhus', GetText(RequestJson, 'prefill.city'), 'Without a member the prefill must fall back to the entry city.');
        _Assert.AreEqual('', GetText(RequestJson, 'prefill.address'), 'Without a member the address must be blank, never the entry notification address.');
    end;

    [Test]
    procedure RegistrationBodyLeavesUnknownBirthdayBlank()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        Member: Record "NPR MM Member";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        RequestJson: JsonObject;
    begin
        Initialize();
        AzureRegistrationSetup.Get(_SetupCodeTok);
        CreateNotificationEntry(MemberNotificationEntry);
        Member.Get(MemberNotificationEntry."Member Entry No.");
        Member.Birthday := 0D;
        Member.Modify();

        RequestJson := CFMemberRegistration.BuildSignupRequestBody(AzureRegistrationSetup, MemberNotificationEntry);

        _Assert.AreEqual('', GetText(RequestJson, 'prefill.birthdate'), 'prefill.birthdate must be blank when the member has no birthday.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure RegistrationStoresShortLink()
    var
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
        ShortUrl: Text;
    begin
        Initialize();
        ShortUrl := _WorkerBaseUrlTok + '/s/' + _ShortCodeTok;
        PrepareResponse(201, StrSubstNo('{"url":"%1","code":"%2"}', ShortUrl, _ShortCodeTok));
        CreateNotificationEntry(MemberNotificationEntry);

        _Assert.IsTrue(AzureMemberRegistration.CreateMemberSignUpReference(MemberNotificationEntry), 'Registration must succeed when the Worker answers 201 with a short link.');

        _Assert.AreEqual(ShortUrl, MemberNotificationEntry.ClientSignUpUrl, 'The short link returned by the Worker must be stored on the notification entry.');
        _Assert.IsTrue(_CapturedPath.EndsWith('/internal/signup-requests'), 'The registration must be posted to the signup-requests route.');
    end;

    [Test]
    procedure SignUpPhoneNoGetsCountryCodeFromSmsSetup()
    var
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        // [GIVEN] SMS Setup with Domestic Phone Prefix +46
        SetDomesticPhonePrefix('+46');

        // [THEN] Only numbers without a country code get the prefix
        _Assert.AreEqual('+4612345678', AzureMemberRegistration.NormalizeSignUpPhoneNo('12 34 56 78'), 'A number without a country code must get the Domestic Phone Prefix.');
        _Assert.AreEqual('+4512345678', AzureMemberRegistration.NormalizeSignUpPhoneNo('0045 12345678'), 'A leading 00 must become + and keep its own country code.');
        _Assert.AreEqual('+4512345678', AzureMemberRegistration.NormalizeSignUpPhoneNo('+45 12 34 56 78'), 'A number with + must only lose its spaces.');
        _Assert.AreEqual('+46701740605', AzureMemberRegistration.NormalizeSignUpPhoneNo('070 174 06 05'), 'Sweden dials the 0 only inside the country, so it must be removed before +46.');

        // [GIVEN] Domestic Phone Prefix +39, where the 0 is part of the number
        SetDomesticPhonePrefix('+39');

        // [THEN] The 0 stays
        _Assert.AreEqual('+390612345678', AzureMemberRegistration.NormalizeSignUpPhoneNo('06 1234 5678'), 'Italy keeps the 0 when dialed from abroad, so it must not be removed.');

        // [GIVEN] Domestic Phone Prefix +36, where local numbers start with 06
        SetDomesticPhonePrefix('+36');

        // [THEN] Both digits are removed
        _Assert.AreEqual('+36201234567', AzureMemberRegistration.NormalizeSignUpPhoneNo('06 20 123 4567'), 'Hungary dials 06 only inside the country, so both digits must be removed before +36.');

        // [GIVEN] Domestic Phone Prefix +375, where local numbers start with 8 0
        SetDomesticPhonePrefix('+375');

        // [THEN] Both digits are removed
        _Assert.AreEqual('+375291234567', AzureMemberRegistration.NormalizeSignUpPhoneNo('8 029 123 45 67'), 'Belarus dials 8 0 only inside the country, so both digits must be removed before +375.');

        // [GIVEN] Domestic Phone Prefix +54, where a local mobile number has 0 in front and 15 after the area code
        SetDomesticPhonePrefix('+54');

        // [THEN] The number gets the international mobile form with 9
        _Assert.AreEqual('+5491123456789', AzureMemberRegistration.NormalizeSignUpPhoneNo('011 15 2345 6789'), 'An Argentine mobile must lose 0 and 15 and get 9 in front of the area code.');

        // [GIVEN] Domestic Phone Prefix +45, where no number starts with 0
        SetDomesticPhonePrefix('+45');

        // [WHEN] A number without a country code starts with 0
        ClearLastError();
        asserterror AzureMemberRegistration.NormalizeSignUpPhoneNo('070 174 06 05');

        // [THEN] It is refused, because it cannot be a Danish number
        _Assert.IsTrue(GetLastErrorText().Contains('070 174 06 05'), StrSubstNo('The error must name the number. Got: %1', GetLastErrorText()));
    end;

    [Test]
    procedure SignUpPhoneNoWithoutCountryCodeNeedsDomesticPrefix()
    var
        SMSSetup: Record "NPR SMS Setup";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        // [GIVEN] SMS Setup without a Domestic Phone Prefix
        SetDomesticPhonePrefix('');

        // [THEN] A number with a country code is accepted as before
        _Assert.AreEqual('+4512345678', AzureMemberRegistration.NormalizeSignUpPhoneNo('+4512345678'), 'A number with + must not need the Domestic Phone Prefix.');

        // [WHEN] The number has no country code
        ClearLastError();
        asserterror AzureMemberRegistration.NormalizeSignUpPhoneNo('12345678');

        // [THEN] No country code is guessed and the error names the setup field
        _Assert.IsTrue(GetLastErrorText().Contains(SMSSetup.FieldCaption("Domestic Phone Prefix")), StrSubstNo('The error must name the setup field. Got: %1', GetLastErrorText()));
    end;

    [Test]
    procedure SignUpPhoneNoIgnoresPrefixWithoutPlus()
    var
        SMSSetup: Record "NPR SMS Setup";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        // [GIVEN] SMS Setup with a Domestic Phone Prefix written without +, which the SMS sender does not read as +45
        SetDomesticPhonePrefix('45');

        // [WHEN] The number has no country code
        ClearLastError();
        asserterror AzureMemberRegistration.NormalizeSignUpPhoneNo('12345678');

        // [THEN] The prefix is not used, and the error names the setup field
        _Assert.IsTrue(GetLastErrorText().Contains(SMSSetup.FieldCaption("Domestic Phone Prefix")), StrSubstNo('The error must name the setup field. Got: %1', GetLastErrorText()));
    end;

    [Test]
    procedure SignUpPhoneNoWithOtherCharactersIsRejected()
    var
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        // [GIVEN] SMS Setup with Domestic Phone Prefix +46
        SetDomesticPhonePrefix('+46');

        // [WHEN] The number has a character that is not a digit
        ClearLastError();
        asserterror AzureMemberRegistration.NormalizeSignUpPhoneNo('12-34-56-78');

        // [THEN] The error names the number
        _Assert.IsTrue(GetLastErrorText().Contains('12-34-56-78'), StrSubstNo('The error must name the number. Got: %1', GetLastErrorText()));
    end;

    local procedure SetDomesticPhonePrefix(DomesticPhonePrefix: Text[20])
    var
        SMSSetup: Record "NPR SMS Setup";
    begin
        if not SMSSetup.Get() then begin
            SMSSetup.Init();
            SMSSetup.Insert();
        end;
        SMSSetup."Domestic Phone Prefix" := DomesticPhonePrefix;
        SMSSetup.Modify();
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure RegistrationWithNullLinkFails()
    var
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        Initialize();
        PrepareResponse(200, '{"url":null,"code":null}');
        CreateNotificationEntry(MemberNotificationEntry);

        ClearLastError();
        _Assert.IsFalse(AzureMemberRegistration.CreateMemberSignUpReference(MemberNotificationEntry), 'A null url must fail the registration instead of building a link without the Worker.');

        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'A null url must not leave a link on the entry.');
        _Assert.IsTrue(GetLastErrorText().Contains(_NoLinkErrTok), StrSubstNo('A null url must fail the registration instead of building a link without the Worker. Got: %1', GetLastErrorText()));
        _Assert.IsTrue(GetLastErrorText().Contains(_WorkerBaseUrlTok), StrSubstNo('The error must name the Worker. Got: %1', GetLastErrorText()));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure RegistrationWithoutBodyFails()
    var
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        Initialize();
        PrepareResponse(200, '');
        CreateNotificationEntry(MemberNotificationEntry);

        ClearLastError();
        _Assert.IsFalse(AzureMemberRegistration.CreateMemberSignUpReference(MemberNotificationEntry), 'An empty answer must fail the registration instead of building a link without the Worker.');

        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'An empty answer must not leave a link on the entry.');
        _Assert.IsTrue(GetLastErrorText().Contains(_NoLinkErrTok), StrSubstNo('An empty answer must fail the registration instead of building a link without the Worker. Got: %1', GetLastErrorText()));
        _Assert.IsTrue(GetLastErrorText().Contains(_WorkerBaseUrlTok), StrSubstNo('The error must name the Worker. Got: %1', GetLastErrorText()));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure ExternalNotificationFailsWhenWorkerReturnsNoLink()
    var
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotification: Codeunit "NPR MM Member Notification";
        MemberEntryNo: Integer;
    begin
        Initialize();
        PrepareResponse(200, '{"url":null,"code":null}');
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);
        MembershipNotification."Notification Method Source" := MembershipNotification."Notification Method Source"::EXTERNAL;
        MembershipNotification.Modify();

        MemberNotification.HandleMembershipNotification(MembershipNotification);

        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(MemberNotificationEntry."Notification Send Status"::FAILED, MemberNotificationEntry."Notification Send Status", 'A notification handed to an external system must fail when the Worker returns no link, so it can be sent again.');
        _Assert.IsTrue(MemberNotificationEntry."Failed With Message".Contains(_NoLinkErrTok), StrSubstNo('The entry must record that the Worker returned no link. Got: %1', MemberNotificationEntry."Failed With Message"));
        _Assert.IsTrue(MemberNotificationEntry."Failed With Message".Contains(_WorkerBaseUrlTok), StrSubstNo('The entry must name the Worker. Got: %1', MemberNotificationEntry."Failed With Message"));
        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'No link must be stored when the Worker returns none.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure RegistrationRejectsShortLinkOnForeignHost()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        SignupUrl: Text;
    begin
        Initialize();
        PrepareResponse(201, StrSubstNo('{"url":"%1","code":"%2"}', _ForeignUrlTok, _ShortCodeTok));
        AzureRegistrationSetup.Get(_SetupCodeTok);
        CreateNotificationEntry(MemberNotificationEntry);

        ClearLastError();
        _Assert.IsFalse(CFMemberRegistration.CreateSignupReference(AzureRegistrationSetup, MemberNotificationEntry, SignupUrl), 'A short link outside the Worker host must be rejected.');

        _Assert.IsTrue(GetLastErrorText().Contains('attacker.example.com'), StrSubstNo('The error must name the rejected link. Got: %1', GetLastErrorText()));
        _Assert.AreEqual('', SignupUrl, 'A rejected link must not be returned.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure RegistrationFailureCarriesWorkerError()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        SignupUrl: Text;
    begin
        Initialize();
        PrepareResponse(422, StrSubstNo('{"error":"%1"}', _WorkerErrorTok));
        AzureRegistrationSetup.Get(_SetupCodeTok);
        CreateNotificationEntry(MemberNotificationEntry);

        ClearLastError();
        _Assert.IsFalse(CFMemberRegistration.CreateSignupReference(AzureRegistrationSetup, MemberNotificationEntry, SignupUrl), 'A non-2xx answer must fail the registration.');

        _Assert.IsTrue(GetLastErrorText().Contains('422'), StrSubstNo('The error must carry the status code. Got: %1', GetLastErrorText()));
        _Assert.IsTrue(GetLastErrorText().Contains(_WorkerErrorTok), StrSubstNo('The error must carry the Worker error text. Got: %1', GetLastErrorText()));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure RegistrationFailureFailsTheEntryWithoutLegacyLink()
    var
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        AzureMemberRegistration: Codeunit "NPR MM AzureMemberRegistration";
    begin
        Initialize();
        PrepareResponse(422, StrSubstNo('{"error":"%1"}', _WorkerErrorTok));
        CreateNotificationEntry(MemberNotificationEntry);

        ClearLastError();
        _Assert.IsFalse(AzureMemberRegistration.CreateMemberSignUpReference(MemberNotificationEntry), 'A refused registration must fail the entry instead of falling back to the legacy link.');

        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'A refused registration must not leave a legacy link on the entry.');
        _Assert.IsTrue(GetLastErrorText().Contains(_WorkerErrorTok), StrSubstNo('The error must carry the Worker error text. Got: %1', GetLastErrorText()));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure ManualWelcomeEntryFailsWhenWorkerRefusesRegistration()
    var
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotification: Codeunit "NPR MM Member Notification";
        MemberEntryNo: Integer;
    begin
        Initialize();
        PrepareResponse(422, StrSubstNo('{"error":"%1"}', _WorkerErrorTok));
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);
        MembershipNotification."Notification Method Source" := MembershipNotification."Notification Method Source"::EXTERNAL;
        MembershipNotification.Modify();

        MemberNotification.HandleMembershipNotification(MembershipNotification);

        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(MemberNotificationEntry."Notification Method"::MANUAL, MemberNotificationEntry."Notification Method", 'An externally addressed notification must create a manual entry.');
        _Assert.AreEqual(MemberNotificationEntry."Notification Send Status"::FAILED, MemberNotificationEntry."Notification Send Status", 'A refused registration must fail a manual entry instead of marking it sent.');
        _Assert.IsTrue(MemberNotificationEntry."Failed With Message".Contains(_WorkerErrorTok), StrSubstNo('The entry must keep the Worker error text. Got: %1', MemberNotificationEntry."Failed With Message"));
        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'A refused registration must not leave a legacy link on a manual entry.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure SmsWelcomeEntryFailsWithoutQueuingWhenWorkerRefusesRegistration()
    var
        Member: Record "NPR MM Member";
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        SMSLog: Record "NPR SMS Log";
        MemberNotification: Codeunit "NPR MM Member Notification";
        MemberEntryNo: Integer;
    begin
        Initialize();
        PrepareResponse(422, StrSubstNo('{"error":"%1"}', _WorkerErrorTok));
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);
        MembershipNotification."Include NP Pass" := false;
        MembershipNotification.Modify();
        Member.Get(MemberEntryNo);
        Member."Notification Method" := Member."Notification Method"::SMS;
        Member."Phone No." := _SmsPhoneNoTok;
        Member.Modify();
        CreateSmsTemplateForNotificationEntries();

        MemberNotification.HandleMembershipNotification(MembershipNotification);

        DeleteSmsTemplateForNotificationEntries();
        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(MemberNotificationEntry."Notification Method"::SMS, MemberNotificationEntry."Notification Method", 'A member who prefers SMS must get an SMS entry.');
        _Assert.AreEqual(MemberNotificationEntry."Notification Send Status"::FAILED, MemberNotificationEntry."Notification Send Status", 'A refused registration must fail an SMS entry instead of marking it sent.');
        _Assert.IsTrue(MemberNotificationEntry."Failed With Message".Contains(_WorkerErrorTok), StrSubstNo('The entry must keep the Worker error text instead of the SMS result. Got: %1', MemberNotificationEntry."Failed With Message"));
        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'A refused registration must not leave a link on an SMS entry.');
        SMSLog.SetRange("Reciepient No.", _SmsPhoneNoTok);
        _Assert.IsTrue(SMSLog.IsEmpty(), 'No SMS must be queued when the Worker refused the registration, since the message would carry no signup link.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure EmailWelcomeEntryFailsWhenWorkerRefusesRegistration()
    var
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotification: Codeunit "NPR MM Member Notification";
        MemberEntryNo: Integer;
    begin
        Initialize();
        PrepareResponse(422, StrSubstNo('{"error":"%1"}', _WorkerErrorTok));
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);
        MembershipNotification."Include NP Pass" := false;
        MembershipNotification.Modify();

        MemberNotification.HandleMembershipNotification(MembershipNotification);

        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(MemberNotificationEntry."Notification Method"::EMAIL, MemberNotificationEntry."Notification Method", 'A member who prefers e-mail must get an e-mail entry.');
        _Assert.AreEqual(MemberNotificationEntry."Notification Send Status"::FAILED, MemberNotificationEntry."Notification Send Status", 'A refused registration must fail an e-mail entry instead of marking it sent.');
        _Assert.IsTrue(MemberNotificationEntry."Failed With Message".Contains(_WorkerErrorTok), StrSubstNo('The entry must keep the Worker error text instead of the e-mail result. Got: %1', MemberNotificationEntry."Failed With Message"));
        _Assert.AreEqual('', MemberNotificationEntry.ClientSignUpUrl, 'A refused registration must not leave a link on an e-mail entry.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure ValidateWorkerIssuesShortLinkForProbeSignup()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
    begin
        Initialize();
        PrepareResponse(201, StrSubstNo('{"url":"%1","code":"%2"}', _WorkerBaseUrlTok + '/s/' + _ShortCodeTok, _ShortCodeTok));
        AzureRegistrationSetup.Get(_SetupCodeTok);

        ClearLastError();
        _Assert.IsTrue(CFMemberRegistration.ValidateWorker(AzureRegistrationSetup), StrSubstNo('Validation must pass when the Worker issues a short link for the probe signup. Got: %1', GetLastErrorText()));

        _Assert.IsTrue(_CapturedImageDeletePath.Contains('/api/images/'), StrSubstNo('Validation must probe the image route. Got %1', _CapturedImageDeletePath));
        _Assert.IsTrue(_CapturedPath.EndsWith('/internal/signup-requests'), StrSubstNo('Validation must register a probe signup on the signup-requests route. Got %1', _CapturedPath));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure ValidateWorkerReportsRefusedProbeSignup()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
    begin
        Initialize();
        PrepareResponse(422, StrSubstNo('{"error":"%1"}', _WorkerErrorTok));
        AzureRegistrationSetup.Get(_SetupCodeTok);

        ClearLastError();
        _Assert.IsFalse(CFMemberRegistration.ValidateWorker(AzureRegistrationSetup), 'Validation must fail when the Worker refuses the probe signup.');

        _Assert.IsTrue(GetLastErrorText().Contains('422'), StrSubstNo('The error must carry the status code. Got: %1', GetLastErrorText()));
        _Assert.IsTrue(GetLastErrorText().Contains(_QueueNameTok), StrSubstNo('The error must name the partition key. Got: %1', GetLastErrorText()));
        _Assert.IsTrue(GetLastErrorText().Contains(_WorkerErrorTok), StrSubstNo('The error must carry the Worker error text. Got: %1', GetLastErrorText()));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure ValidateWorkerRequiresShortLinkForProbeSignup()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
    begin
        Initialize();
        PrepareResponse(201, '{}');
        AzureRegistrationSetup.Get(_SetupCodeTok);

        ClearLastError();
        _Assert.IsFalse(CFMemberRegistration.ValidateWorker(AzureRegistrationSetup), 'Validation must fail when the Worker registers the probe signup without a short link.');

        _Assert.IsTrue(GetLastErrorText().Contains(_QueueNameTok), StrSubstNo('The error must name the partition key. Got: %1', GetLastErrorText()));
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure WelcomeEntryKeepsSetupTemplateWithoutNPEmailTemplate()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotification: Codeunit "NPR MM Member Notification";
        NewEmailExperienceFeature: Codeunit "NPR NewEmailExpFeature";
        MemberEntryNo: Integer;
    begin
        // [SCENARIO] With the new e-mail experience on and no NP e-mail template on the registration setup, the signup entry keeps the welcome notification's template
        // [GIVEN] The new e-mail experience is on and the registration setup has only an old e-mail template
        Initialize();
        PrepareResponse(201, StrSubstNo('{"url":"%1","code":"%2"}', _WorkerBaseUrlTok + '/s/' + _ShortCodeTok, _ShortCodeTok));
        NewEmailExperienceFeature.SetFeatureEnabled(true);
        AzureRegistrationSetup.Get(_SetupCodeTok);
        AzureRegistrationSetup.EmailTemplate := _LegacyEmailTemplateTok;
        AzureRegistrationSetup.Modify();
        // [GIVEN] A member signed up on a membership item that uses the registration setup
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);

        // [WHEN] The welcome notification is handled
        MemberNotification.HandleMembershipNotification(MembershipNotification);

        // [THEN] The member's notification entry carries the welcome notification's template
        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(_SetupTemplateTok, MemberNotificationEntry."Template Filter Value", 'A blank NP E-mail Template must not replace the template of the welcome notification.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure WelcomeEntryUsesNPEmailTemplate()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotification: Codeunit "NPR MM Member Notification";
        NewEmailExperienceFeature: Codeunit "NPR NewEmailExpFeature";
        MemberEntryNo: Integer;
    begin
        // [SCENARIO] With the new e-mail experience on, the signup entry carries the NP e-mail template of the registration setup
        // [GIVEN] The new e-mail experience is on and the registration setup has an old e-mail template and a 20-character NP e-mail template
        Initialize();
        PrepareResponse(201, StrSubstNo('{"url":"%1","code":"%2"}', _WorkerBaseUrlTok + '/s/' + _ShortCodeTok, _ShortCodeTok));
        NewEmailExperienceFeature.SetFeatureEnabled(true);
        AzureRegistrationSetup.Get(_SetupCodeTok);
        AzureRegistrationSetup.EmailTemplate := _LegacyEmailTemplateTok;
        AzureRegistrationSetup.NPEmailTemplate := _NPEmailTemplateTok;
        AzureRegistrationSetup.Modify();
        // [GIVEN] A member signed up on a membership item that uses the registration setup
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);

        // [WHEN] The welcome notification is handled
        MemberNotification.HandleMembershipNotification(MembershipNotification);

        // [THEN] The member's notification entry carries the NP e-mail template
        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(_NPEmailTemplateTok, MemberNotificationEntry."Template Filter Value", 'With the new e-mail experience on, the signup entry must carry the NP E-mail Template of the registration setup.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure WelcomeEntryKeepsOldTemplateWhenWalletIsSentSeparately()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MembershipNotification: Record "NPR MM Membership Notific.";
        MemberNotificationEntry: Record "NPR MM Member Notific. Entry";
        MemberNotification: Codeunit "NPR MM Member Notification";
        NewEmailExperienceFeature: Codeunit "NPR NewEmailExpFeature";
        MemberEntryNo: Integer;
    begin
        // [SCENARIO] When the wallet goes out in its own welcome e-mail and no NP e-mail template is set, the signup entry keeps the old template instead of repeating the welcome template
        // [GIVEN] The new e-mail experience is on and the registration setup allows an anonymous wallet and has only an old e-mail template
        Initialize();
        PrepareResponse(201, StrSubstNo('{"url":"%1","code":"%2"}', _WorkerBaseUrlTok + '/s/' + _ShortCodeTok, _ShortCodeTok));
        NewEmailExperienceFeature.SetFeatureEnabled(true);
        AzureRegistrationSetup.Get(_SetupCodeTok);
        AzureRegistrationSetup.EmailTemplate := _LegacyEmailTemplateTok;
        AzureRegistrationSetup.AllowAnonymousWallet := true;
        AzureRegistrationSetup.Modify();
        // [GIVEN] A member signed up on a membership item that uses the registration setup, so the welcome notification is split into a signup and a wallet notification
        CreateSignupWelcomeNotification(MembershipNotification, MemberEntryNo);

        // [WHEN] The signup welcome notification is handled
        MemberNotification.HandleMembershipNotification(MembershipNotification);

        // [THEN] The signup entry carries the old e-mail template, as before this change
        MemberNotificationEntry.Get(MembershipNotification."Entry No.", MemberEntryNo);
        _Assert.AreEqual(_LegacyEmailTemplateTok, MemberNotificationEntry."Template Filter Value", 'With the wallet in its own e-mail, a blank NP E-mail Template must not make the signup e-mail repeat the welcome template.');
    end;

    [Test]
    procedure UpgradeCopiesOnlyMemberNotificationNPEmailTemplates()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        UPGMMSignupNPEmail: Codeunit "NPR UPG MM Signup NP Email";
    begin
        // [SCENARIO] The upgrade copies the old e-mail template into the NP e-mail template only when it names an NP member notification template
        // [GIVEN] One setup whose old template code is an NP member notification template, and one whose code is an NP template of another data provider
        CreateNPEmailTemplate(_UpgSignupTok, "NPR DynTemplateDataProvider"::MEMBER_NOTIFICATION);
        CreateNPEmailTemplate(_UpgOtherTok, "NPR DynTemplateDataProvider"::TICKET_NOTIFICATION);
        CreateSetupWithOldEmailTemplate(_UpgSignupTok);
        CreateSetupWithOldEmailTemplate(_UpgOtherTok);

        // [WHEN] The upgrade step runs
        UPGMMSignupNPEmail.CopySignupNPEmailTemplates();

        // [THEN] Only the setup that points at a member notification template gets it as NP e-mail template
        AzureRegistrationSetup.Get(_UpgSignupTok);
        _Assert.AreEqual(_UpgSignupTok, AzureRegistrationSetup.NPEmailTemplate, 'An old template code that is also an NP member notification template must be copied.');
        AzureRegistrationSetup.Get(_UpgOtherTok);
        _Assert.AreEqual('', AzureRegistrationSetup.NPEmailTemplate, 'An old template code whose NP template has another data provider must not be copied.');
    end;

    [Test]
    [HandlerFunctions('AnswerSignupRequest')]
    procedure PushedSignupStoresDisplayablePhoto()
    var
        Member: Record "NPR MM Member";
        AzureLog: Record "NPR MM AzureMemberUpdateLog";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        DataSubjectId: Text[64];
        MemberEntryNo: Integer;
        FailureReason: Text;
        TransientFailure: Boolean;
    begin
        Initialize();
        StoreMemberImagesInBC();
        CreateRegisteredMember(MemberEntryNo, DataSubjectId);
        _ImageBody := _PngDataUrlTok;

        _Assert.IsTrue(CFMemberRegistration.ProcessPushedSignup(DataSubjectId, SignupPayload(), 'signup-2', FailureReason, TransientFailure), FailureReason);
        RestoreMemberImageFeature();

        Member.Get(MemberEntryNo);
        _Assert.IsTrue(Member.Image.HasValue(), 'A PNG photo must be stored on the member.');
        AzureLog.SetRange(DataSubjectId, DataSubjectId);
        AzureLog.FindLast();
        _Assert.AreEqual('', AzureLog.ImageResponseMessage, 'A stored photo must leave no error in the log.');
        _Assert.IsTrue(_CapturedImageDeletePath.Contains(DataSubjectId), 'The stored photo must be deleted from the Worker.');
    end;

    [Test]
    procedure UpdateMemberImageStoresPhotoWithItsDeclaredMediaType()
    var
        Member: Record "NPR MM Member";
        TenantMedia: Record "Tenant Media";
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        DataSubjectId: Text[64];
        MemberEntryNo: Integer;
        Stored: Boolean;
    begin
        Initialize();
        StoreMemberImagesInBC();
        CreateRegisteredMember(MemberEntryNo, DataSubjectId);

        Stored := MembershipManagement.UpdateMemberImage(MemberEntryNo, _PngDataUrlTok);
        RestoreMemberImageFeature();

        _Assert.IsTrue(Stored, 'A PNG photo must be accepted.');
        Member.Get(MemberEntryNo);
        _Assert.IsTrue(Member.Image.HasValue(), 'A PNG photo must be stored on the member.');
        TenantMedia.Get(Member.Image.MediaId());
        _Assert.AreEqual('image/png', TenantMedia."Mime Type", 'The stored photo must carry the media type the sender declared.');
    end;

    [Test]
    procedure UpdateMemberImageStoresWebpPhotoWithItsDeclaredMediaType()
    var
        Member: Record "NPR MM Member";
        TenantMedia: Record "Tenant Media";
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        DataSubjectId: Text[64];
        MemberEntryNo: Integer;
        Stored: Boolean;
    begin
        Initialize();
        StoreMemberImagesInBC();
        CreateRegisteredMember(MemberEntryNo, DataSubjectId);

        Stored := MembershipManagement.UpdateMemberImage(MemberEntryNo, _WebpDataUrlTok);
        RestoreMemberImageFeature();

        _Assert.IsTrue(Stored, 'A WebP photo must be stored; clients read the bytes even where Business Central cannot render them.');
        Member.Get(MemberEntryNo);
        _Assert.IsTrue(Member.Image.HasValue(), 'A WebP photo must be stored on the member.');
        TenantMedia.Get(Member.Image.MediaId());
#if BC27 or BC28
        _Assert.AreEqual('application/octet-stream', TenantMedia."Mime Type", 'On BC 27 and BC 28, WebP photos fall back to application/octet-stream so BC stores the bytes instead of rejecting them.');
#else
        _Assert.AreEqual('image/webp', TenantMedia."Mime Type", 'The stored photo must carry the media type the sender declared instead of application/octet-stream.');
#endif
    end;

    [Test]
    procedure UpdateMemberImageFallsBackToOctetStreamForUnsupportedMediaType()
    var
        Member: Record "NPR MM Member";
        TenantMedia: Record "Tenant Media";
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        DataSubjectId: Text[64];
        MemberEntryNo: Integer;
        Stored: Boolean;
    begin
        Initialize();
        StoreMemberImagesInBC();
        CreateRegisteredMember(MemberEntryNo, DataSubjectId);

        Stored := MembershipManagement.UpdateMemberImage(MemberEntryNo, _HeicDataUrlTok);
        RestoreMemberImageFeature();

        _Assert.IsTrue(Stored, 'An unsupported image format must still be stored instead of throwing.');
        Member.Get(MemberEntryNo);
        _Assert.IsTrue(Member.Image.HasValue(), 'The unsupported image bytes must be stored on the member.');
        TenantMedia.Get(Member.Image.MediaId());
        _Assert.AreEqual('application/octet-stream', TenantMedia."Mime Type", 'Unsupported image MIME types must fall back to 2-argument ImportStream and store as application/octet-stream.');
    end;

    [Test]
    procedure DataUrlMediaTypeIsReadFromThePrefix()
    var
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
    begin
        _Assert.AreEqual('image/webp', MembershipManagement.GetDataUrlMediaType(_WebpDataUrlTok), 'The media type must be read from the data url prefix.');
        _Assert.AreEqual('image/jpeg', MembershipManagement.GetDataUrlMediaType('data:IMAGE/JPEG;charset=utf-8;base64,/9j/'), 'The media type must be lower cased and stripped of parameters.');
        _Assert.AreEqual('', MembershipManagement.GetDataUrlMediaType('/9j/4AAQSkZJRg=='), 'Plain base64 without a prefix has no declared media type.');
    end;

    [HttpClientHandler]
    procedure AnswerSignupRequest(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        case Request.RequestType() of
            HttpRequestType::Get:
                begin
                    Response.HttpStatusCode := 200;
                    Response.Content.WriteFrom(_ImageBody);
                    exit(false);
                end;
            HttpRequestType::Delete:
                begin
                    _CapturedImageDeletePath := Request.Path();
                    Response.HttpStatusCode := 204;
                    exit(false);
                end;
        end;

        _CapturedPath := Request.Path();

        Response.HttpStatusCode := _ResponseStatusCode;
        Response.Content.WriteFrom(_ResponseBody);
        exit(false);
    end;

    local procedure Initialize()
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
    begin
        _CapturedPath := '';
        _CapturedImageDeletePath := '';
        _ImageBody := '';
        SandboxSecretInjection.AddSecret(_ApiKeySecretNameTok, 'test-api-key');
        SandboxSecretInjection.AddSecret(_ImageTokenSecretNameTok, 'test-image-token');
        CreateCloudflareSetup();
    end;

    local procedure StoreMemberImagesInBC()
    var
        MemberImageMediaFeature: Codeunit "NPR MemberImageMediaFeature";
    begin
        MemberImageMediaFeature.AddFeature();
        _WasMemberMediaInCloudflare := MemberImageMediaFeature.IsFeatureEnabled();
        MemberImageMediaFeature.SetFeatureEnabled(false);
    end;

    local procedure RestoreMemberImageFeature()
    var
        MemberImageMediaFeature: Codeunit "NPR MemberImageMediaFeature";
    begin
        MemberImageMediaFeature.SetFeatureEnabled(_WasMemberMediaInCloudflare);
    end;

    local procedure CreateRegisteredMember(var MemberEntryNo: Integer; var DataSubjectId: Text[64])
    var
        MemberItem: Record Item;
        MemberCommunity: Record "NPR MM Member Community";
        Membership: Record "NPR MM Membership";
        MembershipRole: Record "NPR MM Membership Role";
        AzureLog: Record "NPR MM AzureMemberUpdateLog";
        MemberInfoCapture: Record "NPR MM Member Info Capture";
        MemberLibrary: Codeunit "NPR Library - Member Module";
        MemberApiLibrary: Codeunit "NPR Library - Member XML API";
        LibraryInventory: Codeunit "NPR Library - Inventory";
        MembershipCode: Code[20];
        LoyaltyProgramCode: Code[20];
        MembershipEntryNo: Integer;
        ResponseMessage: Text;
    begin
        MemberLibrary.Initialize();
        LibraryInventory.CreateItem(MemberItem);
        MembershipCode := MemberLibrary.GenerateCode20();
        MemberCommunity.Get(MemberLibrary.SetupCommunity_Simple());
        MemberLibrary.SetupMembership_Simple(MemberCommunity.Code, MembershipCode, LoyaltyProgramCode, 'Signup push');
        MemberLibrary.SetupSimpleMembershipSalesItem(MemberItem."No.", MembershipCode);
        _Assert.IsTrue(MemberApiLibrary.CreateMembership(MemberItem."No.", MembershipEntryNo, ResponseMessage), ResponseMessage);
        Membership.Get(MembershipEntryNo);
        MemberLibrary.SetRandomMemberInfoData(MemberInfoCapture);
        _Assert.IsTrue(MemberApiLibrary.AddMembershipMember(Membership, MemberInfoCapture, MemberEntryNo, ResponseMessage), ResponseMessage);

        DataSubjectId := CopyStr(UpperCase(DelChr(Format(CreateGuid()), '=', '{}-')), 1, MaxStrLen(DataSubjectId));
        MembershipRole.SetRange("Membership Entry No.", MembershipEntryNo);
        MembershipRole.SetRange("Member Entry No.", MemberEntryNo);
        MembershipRole.FindFirst();
        MembershipRole."GDPR Data Subject Id" := DataSubjectId;
        MembershipRole.Modify();

        AzureLog.Init();
        AzureLog.SetupCode := _SetupCodeTok;
        AzureLog.DataSubjectId := DataSubjectId;
        AzureLog.Insert();
    end;

    local procedure SignupPayload(): Text
    var
        Base64: Codeunit "Base64 Convert";
        MemberJson: JsonObject;
        MemberText: Text;
    begin
        MemberJson.Add('fn', 'Anna');
        MemberJson.Add('ln', 'Signup');
        MemberJson.Add('em', 'anna.signup@example.com');
        MemberJson.Add('pn', '+4512345678');
        MemberJson.WriteTo(MemberText);
        exit(Base64.ToBase64(MemberText));
    end;

    local procedure PrepareResponse(StatusCode: Integer; Body: Text)
    begin
        _ResponseStatusCode := StatusCode;
        _ResponseBody := Body;
    end;

    local procedure CreateCloudflareSetup()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
    begin
        if (AzureRegistrationSetup.Get(_SetupCodeTok)) then
            AzureRegistrationSetup.Delete();

        AzureRegistrationSetup.Init();
        AzureRegistrationSetup.AzureRegistrationSetupCode := _SetupCodeTok;
        AzureRegistrationSetup.Provider := AzureRegistrationSetup.Provider::Cloudflare;
        AzureRegistrationSetup.QueueName := _QueueNameTok;
        AzureRegistrationSetup.CFWorkerBaseUrl := _WorkerBaseUrlTok;
        AzureRegistrationSetup.Enabled := true;
        AzureRegistrationSetup.Insert();
    end;

    local procedure CreateNotificationEntry(var MemberNotificationEntry: Record "NPR MM Member Notific. Entry")
    begin
        MemberNotificationEntry.Init();
        MemberNotificationEntry.AzureRegistrationSetupCode := _SetupCodeTok;
        MemberNotificationEntry.DataSubjectId := _DataSubjectIdTok;
        MemberNotificationEntry."Member Entry No." := CreateMember();
        MemberNotificationEntry."First Name" := 'Anna';
        MemberNotificationEntry."Last Name" := 'Hansen';
        MemberNotificationEntry."E-Mail Address" := 'anna@example.com';
        MemberNotificationEntry."Phone No." := '+4512345678';
        MemberNotificationEntry.Address := 'anna@example.com';
        MemberNotificationEntry."Post Code Code" := '8000';
        MemberNotificationEntry.City := 'Aarhus';
        MemberNotificationEntry."Country Code" := 'DK';
        MemberNotificationEntry.Birthday := DMY2Date(15, 6, 1985);
    end;

    local procedure CreateMember(): Integer
    var
        Member: Record "NPR MM Member";
    begin
        Member.Init();
        Member."First Name" := 'Anna';
        Member."Last Name" := 'Hansen';
        Member."E-Mail Address" := 'anna@example.com';
        Member."Phone No." := '+4512345678';
        Member.Address := 'Bredgade 10, 2.tv';
        Member."Post Code Code" := '1260';
        Member.City := 'Copenhagen';
        Member."Country Code" := 'DK';
        Member.Birthday := DMY2Date(15, 6, 1985);
        Member.Insert();
        exit(Member."Entry No.");
    end;

    local procedure CreateSmsTemplateForNotificationEntries()
    var
        SMSTemplateHeader: Record "NPR SMS Template Header";
        SMSTemplateLine: Record "NPR SMS Template Line";
    begin
        DeleteSmsTemplateForNotificationEntries();
        SMSTemplateHeader.Init();
        SMSTemplateHeader.Code := _SmsTemplateTok;
        SMSTemplateHeader."Table No." := Database::"NPR MM Member Notific. Entry";
        SMSTemplateHeader.Insert();
        SMSTemplateLine.Init();
        SMSTemplateLine."Template Code" := SMSTemplateHeader.Code;
        SMSTemplateLine."Line No." := 10000;
        SMSTemplateLine."SMS Text" := 'Complete your signup';
        SMSTemplateLine.Insert();
    end;

    local procedure DeleteSmsTemplateForNotificationEntries()
    var
        SMSTemplateHeader: Record "NPR SMS Template Header";
        SMSTemplateLine: Record "NPR SMS Template Line";
    begin
        SMSTemplateLine.SetRange("Template Code", _SmsTemplateTok);
        SMSTemplateLine.DeleteAll();
        if (SMSTemplateHeader.Get(_SmsTemplateTok)) then
            SMSTemplateHeader.Delete();
    end;

    local procedure CreateSignupWelcomeNotification(var MembershipNotification: Record "NPR MM Membership Notific."; var MemberEntryNo: Integer)
    var
        MemberItem: Record Item;
        MemberCommunity: Record "NPR MM Member Community";
        Membership: Record "NPR MM Membership";
        MembershipSalesSetup: Record "NPR MM Members. Sales Setup";
        NotificationSetup: Record "NPR MM Member Notific. Setup";
        MemberInfoCapture: Record "NPR MM Member Info Capture";
        MemberLibrary: Codeunit "NPR Library - Member Module";
        MemberApiLibrary: Codeunit "NPR Library - Member XML API";
        LibraryInventory: Codeunit "NPR Library - Inventory";
        MembershipCode: Code[20];
        LoyaltyProgramCode: Code[20];
        MembershipEntryNo: Integer;
        ApiStatus: Boolean;
        ResponseMessage: Text;
    begin
        MemberLibrary.Initialize();
        LibraryInventory.CreateItem(MemberItem);
        MembershipCode := MemberLibrary.GenerateCode20();
        MemberCommunity.Get(MemberLibrary.SetupCommunity_Simple());
        MemberLibrary.SetupMembership_Simple(MemberCommunity.Code, MembershipCode, LoyaltyProgramCode, 'Signup welcome');
        MemberLibrary.SetupSimpleMembershipSalesItem(MemberItem."No.", MembershipCode);
        MemberLibrary.SetupWelcomeNotification(_WelcomeSetupCodeTok, MemberCommunity.Code, MembershipCode);

        NotificationSetup.Get(_WelcomeSetupCodeTok);
        NotificationSetup."Template Filter Value" := _SetupTemplateTok;
        NotificationSetup.Modify();

        MembershipSalesSetup.Get(MembershipSalesSetup.Type::ITEM, MemberItem."No.");
        MembershipSalesSetup.AzureMemberRegSetupCode := _SetupCodeTok;
        MembershipSalesSetup.Modify();

        ApiStatus := MemberApiLibrary.CreateMembership(MemberItem."No.", MembershipEntryNo, ResponseMessage);
        _Assert.IsTrue(ApiStatus, ResponseMessage);
        Membership.Get(MembershipEntryNo);
        MemberLibrary.SetRandomMemberInfoData(MemberInfoCapture);
        ApiStatus := MemberApiLibrary.AddMembershipMember(Membership, MemberInfoCapture, MemberEntryNo, ResponseMessage);
        _Assert.IsTrue(ApiStatus, ResponseMessage);

        MembershipNotification.SetRange("Membership Entry No.", MembershipEntryNo);
        MembershipNotification.SetRange("Member Entry No.", MemberEntryNo);
        MembershipNotification.SetRange("Notification Trigger", MembershipNotification."Notification Trigger"::WELCOME);
        MembershipNotification.SetRange(AzureRegistrationSetupCode, _SetupCodeTok);
        MembershipNotification.FindFirst();
    end;

    local procedure CreateNPEmailTemplate(TemplateId: Code[20]; DataProvider: Enum "NPR DynTemplateDataProvider")
    var
        NPEmailTemplate: Record "NPR NPEmailTemplate";
    begin
        if (NPEmailTemplate.Get(TemplateId)) then
            NPEmailTemplate.Delete();

        NPEmailTemplate.Init();
        NPEmailTemplate.TemplateId := TemplateId;
        NPEmailTemplate.DataProvider := DataProvider;
        NPEmailTemplate.Insert();
    end;

    local procedure CreateSetupWithOldEmailTemplate(SetupCode: Code[10])
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
    begin
        if (AzureRegistrationSetup.Get(SetupCode)) then
            AzureRegistrationSetup.Delete();

        AzureRegistrationSetup.Init();
        AzureRegistrationSetup.AzureRegistrationSetupCode := SetupCode;
        AzureRegistrationSetup.EmailTemplate := SetupCode;
        AzureRegistrationSetup.Insert();
    end;

    local procedure GetText(Json: JsonObject; Path: Text): Text
    var
        Token: JsonToken;
    begin
        if (not Json.SelectToken(Path, Token)) then
            exit('');
        exit(Token.AsValue().AsText());
    end;

    local procedure HasKey(Json: JsonObject; ObjectPath: Text; KeyName: Text): Boolean
    var
        Token: JsonToken;
    begin
        if (not Json.SelectToken(ObjectPath, Token)) then
            exit(false);
        exit(Token.AsObject().Contains(KeyName));
    end;
}
