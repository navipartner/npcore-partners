codeunit 6151383 "NPR MM AzureMemberRegistration"
{
    Access = Internal;

    var
        _AzureKeyVaultNamePrefix: Label 'MM-SignUp-SAS-%1', Locked = true, Comment = '%1 is storage account name';
        _AzureKeyVaultBlobNamePrefix: Label 'MM-SignUpImage-SAS-%1', Locked = true, Comment = '%1 is storage account name';

    trigger OnRun()
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        ProcessCount: Integer;
        FailedCount: Integer;
    begin
        AzureRegistrationSetup.SetFilter(Enabled, '=%1', true);
        AzureRegistrationSetup.SetFilter(EnableDequeuing, '=%1', true);
        AzureRegistrationSetup.SetFilter(Provider, '=%1', AzureRegistrationSetup.Provider::Azure);
        if (AzureRegistrationSetup.FindSet()) then begin
            repeat
                repeat
                    ProcessMemberUpdateQueue(AzureRegistrationSetup.AzureRegistrationSetupCode, ProcessCount, FailedCount);
                until ((ProcessCount = 0) or (not AzureRegistrationSetup.DequeueUntilEmpty));
            until (AzureRegistrationSetup.Next() = 0);
        end;
    end;

    internal procedure ProcessMemberUpdateQueue(AzureRegistrationSetupCode: Code[10]; var ProcessCount: Integer; var FailCount: Integer)
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        MembershipManagement: Codeunit "NPR MM MembershipMgtInternal";
        QueueMessageListText: Text;
        XmlDoc: XmlDocument;
        MessageList: XmlElement;
        Messages: XmlNodeList;
        Message: XmlNode;
        NpXmlDomMgt: Codeunit "NPR NpXml Dom Mgt.";
        MessageId: Text[64];
        PopReceipt: Text[64];
        DataSubjectId: Text[64];
        MemberJson: JsonObject;
        ImageB64: Text;
        VisibilityTimeout: Integer;
        HaveImage: Boolean;
        ResponseReason: Text;
    begin
        if (not AzureRegistrationSetup.Get(AzureRegistrationSetupCode)) then
            exit;

        if (not AzureRegistrationSetup.Enabled) then
            exit;

        if (AzureRegistrationSetup.Provider <> AzureRegistrationSetup.Provider::Azure) then
            exit;

        AzureRegistrationSetup.TestField(EnableDequeuing);
        VisibilityTimeout := AzureRegistrationSetup.DequeueBatchSize * 5; // Seconds until elements will be visible in queue again, when not completely processed. Only an issue when long update times and multiple jobs pulling from queue

        DequeueMemberRegistrations(AzureRegistrationSetup.AzureStorageAccountName, AzureRegistrationSetup.QueueName, AzureRegistrationSetup.DequeueBatchSize, VisibilityTimeout, QueueMessageListText);
        XmlDocument.ReadFrom(QueueMessageListText, XmlDoc);
        XmlDoc.GetRoot(MessageList);

        if (not NpXmlDomMgt.FindNodes(MessageList.AsXmlNode(), 'QueueMessagesList/QueueMessage', Messages)) then
            exit;

        foreach Message in Messages do begin
            if (DecodeMessage(Message.AsXmlElement(), MessageId, PopReceipt, DataSubjectId, MemberJson)) then begin

                ClearLastError();
                ResponseReason := '';
                HaveImage := GetMemberImage(AzureRegistrationSetup.AzureStorageAccountName, DataSubjectId, ImageB64);
                if (not HaveImage) then
                    ResponseReason := GetLastErrorText();

                if (MembershipManagement.UpdateMember(DataSubjectId, MemberJson, ImageB64)) then begin
                    if (HaveImage) then
                        if (not DeleteMemberImage(AzureRegistrationSetup.AzureStorageAccountName, DataSubjectId)) then
                            ResponseReason := GetLastErrorText(); // not fatal to not delete the image

                    DeleteQueuedMessage(AzureRegistrationSetup.AzureStorageAccountName, AzureRegistrationSetup.QueueName, MessageId, PopReceipt);
                end;

                UpdateReceiveAzureLog(DataSubjectId, MemberJson, HaveImage, ImageB64, ResponseReason);
                Commit();

                ProcessCount += 1;
            end else begin
                FailCount += 1;
            end;
        end;
    end;

#pragma warning disable AA0150 // Suppress warning about not changing the var declared parameter
    internal procedure UpdateReceiveAzureLog(DataSubjectId: Text[64]; MemberJson: JsonObject; HaveImage: Boolean; var ImageB64: Text; ResponseReason: Text)
    var
        JToken: JsonToken;
        TokenJToken: JsonToken;
        SignUpJson: JsonObject;
        AzureLog: Record "NPR MM AzureMemberUpdateLog";
    begin
        AzureLog.SetCurrentKey(DataSubjectId);
        AzureLog.SetFilter(DataSubjectId, '=%1', DataSubjectId);
        if (not AzureLog.FindLast()) then
            exit;

        if (MemberJson.Get('m', JToken)) then
            MemberJson := JToken.AsObject();

        if (not MemberJson.Get('su', JToken)) then begin
            AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::UNKNOWN;
        end else begin
            SignUpJson := JToken.AsObject();
            if (not SignUpJson.Get('pv', JToken)) then begin
                AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::UNKNOWN;
            end else begin
                if (SignUpJson.Get('tn', TokenJToken)) then
                    AzureLog.Token := CopyStr(TokenJToken.AsValue().AsText(), 1, MaxStrLen(AzureLog.Token));

                case (LowerCase(JToken.AsValue().AsText())) of
                    'email':
                        begin
                            AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::EMAIL;
                            if (MemberJson.Get('em', JToken)) then
                                AzureLog.Token := CopyStr(JToken.AsValue().AsText(), 1, MaxStrLen(AzureLog.Token));
                        end;
                    'facebook':
                        AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::FACEBOOK;
                    'apple':
                        AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::APPLE;
                    'google':
                        AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::GOOGLE;
                    else
                        AzureLog.RegistrationMethod := AzureLog.RegistrationMethod::UNKNOWN;
                end;
            end;
        end;

        AzureLog.HaveImage := HaveImage;
        AzureLog.ImageLength := StrLen(ImageB64);
        AzureLog.ImageB64Taste := CopyStr(ImageB64, 1, MaxStrLen(AzureLog.ImageB64Taste));
        AzureLog.ImageResponseMessage := CopyStr(ResponseReason, 1, MaxStrLen(AzureLog.ImageResponseMessage));

        AzureLog.ResponseReceived := CurrentDateTime();
        AzureLog.Modify();
    end;
#pragma warning restore AA0150


#pragma warning disable AA0139
    [TryFunction]
    internal procedure DecodeMessage(QueueMessage: XmlElement; var MessageId: Text[64]; var PopReceipt: Text[64]; var DataSubjectId: Text[64]; var MemberJson: JsonObject)
    var
        NpXmlDomMgt: Codeunit "NPR NpXml Dom Mgt.";
        Base64: Codeunit "Base64 Convert";
        Message: JsonObject;
        JToken: JsonToken;
        PartitionKey: Text[64];
    begin
        // Queue Message
        MessageId := NpXmlDomMgt.GetXmlText(QueueMessage, 'MessageId', 64, true);
        PopReceipt := NpXmlDomMgt.GetXmlText(QueueMessage, 'PopReceipt', 64, true);
        Message.ReadFrom(Base64.FromBase64(NpXmlDomMgt.GetXmlText(QueueMessage, 'MessageText', 0, true)));

        // Message Payload
        Message.Get('PartitionKey', JToken);
        PartitionKey := JToken.AsValue().AsText();

        Message.Get('RowKey', JToken);
        DataSubjectId := JToken.AsValue().AsText();

        Message.Get('Data', JToken);
        MemberJson.ReadFrom(Base64.FromBase64(JToken.AsValue().AsText()));

    end;
#pragma warning restore AA0139

    internal procedure TestBlobFunctions(StorageAccountName: Text[24])
    var
        DataSubjectId: Text[64];
        BlobData: Text;
    begin
        BlobData := 'Foo Bar Baz';
        DataSubjectId := CopyStr(UpperCase(DelChr(Format(CreateGuid()), '=', '{}')), 1, MaxStrLen(DataSubjectId));
        PutMemberImage(StorageAccountName, DataSubjectId, BlobData);
        GetMemberImage(StorageAccountName, DataSubjectId, BlobData);
        DeleteMemberImage(StorageAccountName, DataSubjectId);
    end;

    [TryFunction]
    local procedure GetMemberImage(StorageAccountName: Text[24]; DataSubjectId: Text[64]; var ImageB64: Text)
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        GetBlobUrl: Label 'https://%1.blob.core.windows.net/images/%2?%3', locked = true;
        SharedAccessSignature: Text;
    begin
        ImageB64 := '';
        SharedAccessSignature := GetSecret(_AzureKeyVaultBlobNamePrefix, StorageAccountName);

        Request.Method('GET');
        Request.SetRequestUri(StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, SharedAccessSignature));
        if (not Client.Send(Request, Response)) then
            Error('Client.Send() [GET] URL:%1 - %2', StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, '<redacted>'), GetLastErrorText());

        if (not Response.IsSuccessStatusCode()) then
            Error('%1 [GET] URL:%2 - %3', Response.HttpStatusCode, StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, '<redacted>'), GetLastErrorText());

        Response.Content().ReadAs(ImageB64);
    end;

    [TryFunction]
    local procedure DeleteMemberImage(StorageAccountName: Text[24]; DataSubjectId: Text[64])
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        GetBlobUrl: Label 'https://%1.blob.core.windows.net/images/%2?%3', locked = true;
        SharedAccessSignature: Text;
    begin
        SharedAccessSignature := GetSecret(_AzureKeyVaultBlobNamePrefix, StorageAccountName);

        Request.Method('DELETE');
        Request.SetRequestUri(StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, SharedAccessSignature));
        if (not Client.Send(Request, Response)) then
            Error('Client.Send() [DELETE] URL:%1 - %2', StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, '<redacted>'), GetLastErrorText());

        if (not Response.IsSuccessStatusCode()) then
            Error('%1 [DELETE] URL:%2 - %3', Response.HttpStatusCode, StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, '<redacted>'), GetLastErrorText());
    end;

    [TryFunction]
    local procedure PutMemberImage(StorageAccountName: Text[24]; DataSubjectId: Text[64]; BlobData: Text)
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Header: HttpHeaders;
        Content: HttpContent;
        GetBlobUrl: Label 'https://%1.blob.core.windows.net/images/%2?%3', locked = true;
        SharedAccessSignature: Text;
    begin
        SharedAccessSignature := GetSecret(_AzureKeyVaultBlobNamePrefix, StorageAccountName);
        Content.WriteFrom(BlobData);

        Request.GetHeaders(Header);
        Header.Add('x-ms-blob-type', 'BlockBlob');

        Request.Method('PUT');
        Request.SetRequestUri(StrSubstNo(GetBlobUrl, StorageAccountName, DataSubjectId, SharedAccessSignature));
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (not Response.IsSuccessStatusCode()) then
            Error(GetLastErrorText());
    end;

    [TryFunction]
    internal procedure CheckIfStorageAccountQueueExist(StorageAccountName: Text[24]; QueueName: Text[64])
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Headers: HttpHeaders;
        GetQueueMetaDataUrl: Label 'https://%1.queue.core.windows.net/%2?%3&comp=metadata', Locked = true;
        SharedAccessSignature: Text;
        UnexpectedResponseCodeErr: Label 'Azure service did not return with a HTTP 200 return code (return code was: %1 - %2).';
        HeaderValues: array[10] of Text;
        MsErrorCode: Text;
    begin
        SharedAccessSignature := GetSecret(_AzureKeyVaultNamePrefix, StorageAccountName);

        Request.Method('HEAD');
        Request.SetRequestUri(StrSubstNo(GetQueueMetaDataUrl, StorageAccountName, QueueName, SharedAccessSignature));
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (Response.HttpStatusCode() = 200) then
            exit;

        Headers := Response.Headers();
        if (Headers.Contains('x-ms-error-code')) then
            if (Headers.GetValues('x-ms-error-code', HeaderValues)) then
                MsErrorCode := HeaderValues[1];

        Error(UnexpectedResponseCodeErr, Response.HttpStatusCode(), MsErrorCode);
    end;

    [TryFunction]
    internal procedure CreateStorageAccountQueue(StorageAccountName: Text[24]; QueueName: Text[64])
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Headers: HttpHeaders;
        CreateQueueUrl: Label 'https://%1.queue.core.windows.net/%2?%3', Locked = true;
        SharedAccessSignature: Text;
        UnexpectedResponseCodeErr: Label 'Azure service did not return with a HTTP 201, 204 return code (return code was: %1 - %2).';
        HeaderValues: array[10] of Text;
        MsErrorCode: Text;
    begin
        SharedAccessSignature := GetSecret(_AzureKeyVaultNamePrefix, StorageAccountName);

        Request.Method('PUT');
        Request.SetRequestUri(StrSubstNo(CreateQueueUrl, StorageAccountName, QueueName, SharedAccessSignature));
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (Response.HttpStatusCode() in [201, 204]) then // Created, Already Exists
            exit;

        Headers := Response.Headers();
        if (Headers.Contains('x-ms-error-code')) then
            if (Headers.GetValues('x-ms-error-code', HeaderValues)) then
                MsErrorCode := HeaderValues[1];

        Error(UnexpectedResponseCodeErr, Response.HttpStatusCode(), MsErrorCode);
    end;

    internal procedure CreateMemberSignUpReference(var MemberNotificationEntry: Record "NPR MM Member Notific. Entry"): Boolean
    var
        AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup";
        CFMemberRegistration: Codeunit "NPR MM CFMemberRegistration";
        SignupUrl: Text;
    begin
        AzureRegistrationSetup.Get(MemberNotificationEntry.AzureRegistrationSetupCode);
        if (not AzureRegistrationSetup.Enabled) then
            exit(false);

        if (AzureRegistrationSetup.Provider = AzureRegistrationSetup.Provider::Cloudflare) then begin
            if (GuiAllowed()) then
                CFMemberRegistration.CreateSignupReference(AzureRegistrationSetup, MemberNotificationEntry.DataSubjectId, MemberNotificationEntry."First Name", MemberNotificationEntry."Phone No.", SignupUrl)
            else
                if (not CFMemberRegistration.CreateSignupReference(AzureRegistrationSetup, MemberNotificationEntry.DataSubjectId, MemberNotificationEntry."First Name", MemberNotificationEntry."Phone No.", SignupUrl)) then
                    exit(false);

            if (SignupUrl = '') then
                SignupUrl := BuildSignUpUrl(AzureRegistrationSetup, MemberNotificationEntry.DataSubjectId, MemberNotificationEntry."First Name", MemberNotificationEntry."Phone No.");
            MemberNotificationEntry.ClientSignUpUrl := CopyStr(SignupUrl, 1, MaxStrLen(MemberNotificationEntry.ClientSignUpUrl));
            exit(true);
        end;

        if (not GuiAllowed()) then
            exit(CreateMemberSignUpReference(AzureRegistrationSetup.AzureStorageAccountName, AzureRegistrationSetup.QueueName, MemberNotificationEntry.DataSubjectId));

        CreateMemberSignUpReference(AzureRegistrationSetup.AzureStorageAccountName, AzureRegistrationSetup.QueueName, MemberNotificationEntry.DataSubjectId);
        exit(true);
    end;

    internal procedure BuildSignUpUrl(AzureRegistrationSetup: Record "NPR MM AzureMemberRegSetup"; DataSubjectId: Text[64]; FirstName: Text; PhoneNo: Text): Text
    var
        Base64: Codeunit "Base64 Convert";
        MemberInfoJson: JsonObject;
        MemberInfoText: Text;
        SignUpUrlTok: Label '%1?PartitionKey=%2&RowKey=%3&data=%4', Locked = true;
    begin
        MemberInfoJson.Add('firstName', FirstName);
        MemberInfoJson.Add('phoneNumber', PhoneNo);
        MemberInfoJson.Add('tos', AzureRegistrationSetup.TermsOfServiceUrl);
        MemberInfoJson.WriteTo(MemberInfoText);
        exit(StrSubstNo(SignUpUrlTok, AzureRegistrationSetup.MemberRegistrationUrl, AzureRegistrationSetup.QueueName, DataSubjectId, Base64.ToBase64(MemberInfoText)));
    end;

    [TryFunction]
    local procedure CreateMemberSignUpReference(StorageAccountName: Text[24]; QueueName: Text[64]; DataSubjectId: Text[64])
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Headers: HttpHeaders;
        ContentHeader: HttpHeaders;
        Content: HttpContent;
        InsertIntoTableUrl: Label 'https://%1.table.core.windows.net/SignupRequest?%2', Locked = true;
        SharedAccessSignature: Text;
        UnexpectedResponseCodeErr: Label 'Azure service did not return with a HTTP 201 return code (return code was: %1 - %2).';
        HeaderValues: array[10] of Text;
        MsErrorCode: Text;
        PayloadText: Text;
        MessageBody: JsonObject;
    begin
        SharedAccessSignature := GetSecret(_AzureKeyVaultNamePrefix, StorageAccountName);

        MessageBody.Add('PartitionKey', QueueName);
        MessageBody.Add('RowKey', DataSubjectId);
        MessageBody.Add('TenantId', TenantId());
        MessageBody.Add('CompanyName', CompanyName());

        MessageBody.WriteTo(PayloadText);
        Content.WriteFrom(PayloadText);
        Content.GetHeaders(ContentHeader);

        ContentHeader.Clear();
        ContentHeader.Remove('Content-Type');
        ContentHeader.Add('Content-Type', 'application/json; charset=utf-8');

        Request.GetHeaders(Headers);
        Headers.Add('Accept', '*/*');

        Request.Method('POST');
        Request.SetRequestUri(StrSubstNo(InsertIntoTableUrl, StorageAccountName, SharedAccessSignature));
        Request.Content(Content);

        Client.Timeout(5000);
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (Response.HttpStatusCode() in [201, 409]) then // Created, Conflict (duplicate)
            exit;

        Headers := Response.Headers();
        if (Headers.Contains('x-ms-error-code')) then
            if (Headers.GetValues('x-ms-error-code', HeaderValues)) then
                MsErrorCode := HeaderValues[1];

        Error(UnexpectedResponseCodeErr, Response.HttpStatusCode(), MsErrorCode);
    end;

    [TryFunction]
    local procedure DequeueMemberRegistrations(StorageAccountName: Text[24]; QueueName: Text[64]; BatchSize: Integer; VisibilityTimeout: Integer; var QueueMessageListXml: Text)
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        DequeueFromUrl: Label 'https://%1.queue.core.windows.net/%2/messages?numofmessages=%3&visibilitytimeout=%4&%5', Locked = true;
        SharedAccessSignature: Text;
    begin
        QueueMessageListXml := '';
        SharedAccessSignature := GetSecret(_AzureKeyVaultNamePrefix, StorageAccountName);

        Request.Method('GET');
        Request.SetRequestUri(StrSubstNo(DequeueFromUrl, StorageAccountName, QueueName, BatchSize, VisibilityTimeout, SharedAccessSignature));
        Client.Timeout(5000);
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (not Response.IsSuccessStatusCode) then
            Error(GetLastErrorText());

        Response.Content().ReadAs(QueueMessageListXml);
    end;

    [TryFunction]
    local procedure DeleteQueuedMessage(StorageAccountName: Text[24]; QueueName: Text[64]; MessageId: Text[64]; PopReceipt: Text[64])
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Headers: HttpHeaders;
        Response: HttpResponseMessage;
        DeleteFromQueueUrl: Label 'https://%1.queue.core.windows.net/%2/messages/%3?popreceipt=%4&%5', Locked = true;
        SharedAccessSignature: Text;
        TypeHelper: Codeunit "Type Helper";
        UrlEncodedPopReceipt: Text;
    begin
        SharedAccessSignature := GetSecret(_AzureKeyVaultNamePrefix, StorageAccountName);

        UrlEncodedPopReceipt := PopReceipt;
        TypeHelper.UrlEncode(UrlEncodedPopReceipt);

        Request.Method('DELETE');
        Request.SetRequestUri(StrSubstNo(DeleteFromQueueUrl, StorageAccountName, QueueName, MessageId, UrlEncodedPopReceipt, SharedAccessSignature));
        Request.GetHeaders(Headers);
        Headers.Add('If-Match', '*');

        Client.Timeout(5000);
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (not Response.IsSuccessStatusCode) then
            Error(GetLastErrorText());
    end;

    procedure CreateAzureMemberUpdateJob(var JobQueueEntry: Record "Job Queue Entry"; Silent: Boolean): Boolean
    var
        ConfirmJobCreationQst: Label 'This function will add a new periodic job (Job Queue Entry), responsible for fetching member updates from Azure (if a similar job already exists, system will not add anything).\Are you sure you want to continue?';
    begin
        if (not Silent) then
            if not Confirm(ConfirmJobCreationQst, true) then
                exit(false);
        exit(InitAzureMemberUpdateJob(JobQueueEntry));
    end;

    local procedure InitAzureMemberUpdateJob(var JobQueueEntry: Record "Job Queue Entry"): Boolean
    var
        JobQueueMgt: Codeunit "NPR Job Queue Management";
        NextRunDateFormula: DateFormula;
        JobQueueCategoryTok: Label 'MMAZUREUPD', Locked = true, MaxLength = 10;
        JobQueueDescLbl: Label 'Dequeue and update member information from Azure user input', Locked = true;
    begin
        JobQueueMgt.SetJobTimeout(4, 0);  //4 hours
        JobQueueMgt.SetProtected(true);

        if (JobQueueMgt.InitRecurringJobQueueEntry(
            JobQueueEntry."Object Type to Run"::Codeunit,
            Codeunit::"NPR MM AzureMemberRegistration",
            '',
            JobQueueDescLbl,
            JobQueueMgt.NowWithDelayInSeconds(60),
            000000T,
            000000T,
            NextRunDateFormula,
            JobQueueCategoryTok,
            JobQueueEntry))
        then begin
            JobQueueEntry."No. of Minutes between Runs" := 1;
            JobQueueEntry."Recurring Job" := true;
            JobQueueEntry.Validate("Starting Time", 070001T);
            JobQueueEntry."Ending Time" := 220000T;
            JobQueueEntry.Modify();
            JobQueueMgt.StartJobQueueEntry(JobQueueEntry);
            exit(true);
        end;
    end;

    local procedure GetSecret(LabelPrefix: Text; StorageAccountName: Text[24]): Text
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
    begin
        exit(AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(LabelPrefix, StorageAccountName)));
    end;

    internal procedure NormalizeSignUpPhoneNo(PhoneNoParam: Text): Text[30]
    var
        MemberInfoCapture: Record "NPR MM Member Info Capture";
        SMSSetup: Record "NPR SMS Setup";
        DomesticPhonePrefix: Text;
        PhoneNo: Text;
        CountryCodeMissingErr: Label '%1 ''%2'' has no country code. Start it with + and the country code. If %5 is %6, you can also set %3 on %4 to your country code, for example +45, to add it automatically.', Comment = '%1 = Phone No. field caption, %2 = the phone number that was entered, %3 = Domestic Phone Prefix field caption, %4 = SMS Setup table caption, %5 = SMS Provider field caption, %6 = NaviPartner provider caption';
        LeadingZeroErr: Label '%1 ''%2'' starts with 0, so the country code cannot be added automatically. Start it with + and the country code.', Comment = '%1 = Phone No. field caption, %2 = the phone number that was entered';
        InvalidPhoneNoErr: Label '%1 ''%2'' is not a valid phone number. Use digits only, with an optional + and country code in front.', Comment = '%1 = Phone No. field caption, %2 = the phone number that was entered';
    begin
        PhoneNo := DelChr(PhoneNoParam, '=', ' ');
        if PhoneNo = '' then
            exit('');

        if CopyStr(PhoneNo, 1, 2) = '00' then
            PhoneNo := '+' + CopyStr(PhoneNo, 3);

        if CopyStr(PhoneNo, 1, 1) <> '+' then begin
            DomesticPhonePrefix := GetDomesticPhonePrefix();
            if DomesticPhonePrefix = '' then
                Error(CountryCodeMissingErr, MemberInfoCapture.FieldCaption("Phone No."), PhoneNoParam, SMSSetup.FieldCaption("Domestic Phone Prefix"), SMSSetup.TableCaption(), SMSSetup.FieldCaption("SMS Provider"), Format(SMSSetup."SMS Provider"::NaviPartner));
            PhoneNo := RemoveNationalPrefix(PhoneNo, DomesticPhonePrefix);
            if PhoneNo.StartsWith('0') and not NumberCanStartWithZero(DomesticPhonePrefix) then
                Error(LeadingZeroErr, MemberInfoCapture.FieldCaption("Phone No."), PhoneNoParam);
            PhoneNo := DomesticPhonePrefix + PhoneNo;
        end;

        if (DelChr(CopyStr(PhoneNo, 2), '=', '0123456789') <> '') or (StrLen(PhoneNo) > MaxStrLen(MemberInfoCapture."Phone No.")) then
            Error(InvalidPhoneNoErr, MemberInfoCapture.FieldCaption("Phone No."), PhoneNoParam);

        exit(CopyStr(PhoneNo, 1, MaxStrLen(MemberInfoCapture."Phone No.")));
    end;

    local procedure GetDomesticPhonePrefix() DomesticPhonePrefix: Text
    var
        SMSSetup: Record "NPR SMS Setup";
    begin
        if not SMSSetup.ReadPermission() then
            exit('');
        if not SMSSetup.Get() then
            exit('');

        DomesticPhonePrefix := SMSSetup."Domestic Phone Prefix";
        if (StrLen(DomesticPhonePrefix) < 2) or (CopyStr(DomesticPhonePrefix, 1, 2) = '+0') then
            exit('');
        if (CopyStr(DomesticPhonePrefix, 1, 1) <> '+') or (DelChr(CopyStr(DomesticPhonePrefix, 2), '=', '0123456789') <> '') then
            exit('');
    end;

    local procedure RemoveNationalPrefix(PhoneNo: Text; DomesticPhonePrefix: Text): Text
    var
        TempMatches: Record Matches temporary;
        TempGroups: Record Groups temporary;
        Regex: Codeunit Regex;
        Pattern: Text;
        Replacement: Text;
    begin
        GetNationalPrefixRule(DomesticPhonePrefix, Pattern, Replacement);
        if Pattern = '' then
            exit(PhoneNo);
        Regex.Match(PhoneNo, '^(?:' + Pattern + ')', TempMatches);
        if not TempMatches.FindFirst() then
            exit(PhoneNo);
        if Replacement <> '' then begin
            Regex.Groups(TempMatches, TempGroups);
            if TempGroups.FindLast() and (TempGroups.Length > 0) then
                exit(Regex.Replace(PhoneNo, '^(?:' + Pattern + ')', Replacement));
        end;
        exit(CopyStr(PhoneNo, TempMatches.Length + 1));
    end;

    local procedure GetNationalPrefixRule(DomesticPhonePrefix: Text; var Pattern: Text; var Replacement: Text)
    begin
        Pattern := '';
        Replacement := '';
        case DomesticPhonePrefix of
            '+36':
                Pattern := '06';
            '+7', '+993':
                Pattern := '8';
            '+1', '+692':
                Pattern := '1';
            '+20', '+27', '+31', '+32', '+33', '+40', '+41', '+43', '+46', '+49', '+51', '+53',
            '+58', '+60', '+62', '+63', '+64', '+66', '+84', '+90', '+91', '+92', '+93', '+94',
            '+95', '+98', '+211', '+212', '+213', '+218', '+231', '+232', '+233', '+234', '+243', '+249',
            '+250', '+251', '+252', '+254', '+255', '+256', '+260', '+262', '+263', '+264', '+265', '+291',
            '+353', '+355', '+358', '+359', '+373', '+374', '+377', '+380', '+381', '+382', '+383', '+385',
            '+386', '+387', '+389', '+421', '+508', '+590', '+593', '+594', '+595', '+596', '+598', '+686',
            '+850', '+855', '+856', '+880', '+886', '+961', '+962', '+963', '+964', '+966', '+967', '+970',
            '+971', '+972', '+976', '+977', '+994', '+995', '+996':
                Pattern := '0';
            '+44':
                Pattern := '0|180020';
            '+54':
                begin
                    Pattern := '0?(?:(11|2(?:2(?:02?|[13]|2[13-79]|4[1-6]|5[2457]|6[124-8]|7[1-4]|8[13-6]|9[1267])|3(?:02?|1[467]|2[03-6]|3[13-8]|[49][2' +
                        '-6]|5[2-8]|[67])|4(?:7[3-578]|9)|6(?:[0136]|2[24-6]|4[6-8]?|5[15-8])|80|9(?:0[1-3]|[19]|2\d|3[1-6]|4[02568]?|5[2-4]|6[2-' +
                        '46]|72?|8[23]?))|3(?:3(?:2[79]|6|8[2578])|4(?:0[0-24-9]|[12]|3[5-8]?|4[24-7]|5[4-68]?|6[02-9]|7[126]|8[2379]?|9[1-36-8])' +
                        '|5(?:1|2[1245]|3[237]?|4[1-46-9]|6[2-4]|7[1-6]|8[2-5]?)|6[24]|7(?:[069]|1[1568]|2[15]|3[145]|4[13]|5[14-8]|7[2-57]|8[126' +
                        '])|8(?:[01]|2[15-7]|3[2578]?|4[13-6]|5[4-8]?|6[1-357-9]|7[36-8]?|8[5-8]?|9[124])))15)?';
                    Replacement := '9$1';
                end;
            '+55':
                begin
                    Pattern := '(?:0|90)(?:(1[245]|2[1-35]|31|4[13]|[56]5|99)(\d{10,11}))?';
                    Replacement := '$2';
                end;
            '+57':
                Pattern := '0([3579]|4(?:[14]4|56))?';
            '+61':
                Pattern := '(183[12])|0';
            '+81':
                begin
                    Pattern := '(000[2569]\d{4,6})$|(?:(?:003768)0?)|0';
                    Replacement := '$1';
                end;
            '+82':
                Pattern := '0(8(?:[1-46-8]|5\d\d))?';
            '+86':
                Pattern := '(1(?:[12]\d|79)\d\d)|0';
            '+241':
                begin
                    Pattern := '0(11\d{6}|60\d{6}|61\d{6}|6[256]\d{6}|7[467]\d{6})';
                    Replacement := '$1';
                end;
            '+261':
                begin
                    Pattern := '([24-9]\d{6})$|0';
                    Replacement := '20$1';
                end;
            '+298':
                Pattern := '(10(?:01|[12]0|88))';
            '+352':
                Pattern := '(15(?:0[06]|1[12]|[35]5|4[04]|6[26]|77|88|99)\d)';
            '+370':
                Pattern := '[08]';
            '+375':
                Pattern := '0|80?';
            '+378':
                begin
                    Pattern := '([89]\d{5})$';
                    Replacement := '0549$1';
                end;
            '+423':
                Pattern := '(1001)|0';
            '+506':
                Pattern := '(19(?:0[0-2468]|1[09]|20|66|77|99))';
            '+591':
                Pattern := '0(1\d)?';
            '+672':
                begin
                    Pattern := '([0-258]\d{4})$';
                    Replacement := '3$1';
                end;
        end;
    end;

    local procedure NumberCanStartWithZero(DomesticPhonePrefix: Text): Boolean
    begin
        case DomesticPhonePrefix of
            '+39', '+225', '+226', '+229', '+241', '+242', '+250', '+378', '+992':
                exit(true);
        end;
        exit(false);
    end;
}
