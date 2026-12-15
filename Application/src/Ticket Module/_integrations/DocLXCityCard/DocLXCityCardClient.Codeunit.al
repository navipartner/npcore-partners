codeunit 6184919 "NPR DocLX City Card Client"
{
    Access = Internal;

    var
        _UrlTok: Label 'https://%1%2%3', Locked = true;
        _ValidatePathTok: Label '/v1.1/coupon/validate/', Locked = true;
        _RedeemPathTok: Label '/v1.1/coupon/redeem/', Locked = true;
        _DeviceIdRequiredErr: Label 'A device ID is required to redeem a city card.';
        _InvalidTimeErr: Label 'The stored validation time is not a valid date and time.';
        _PayloadLengthErr: Label 'The city card data cannot be encrypted, because its length is not a multiple of 16 bytes.';

    [NonDebuggable]
    internal procedure CheckAndWrapCipherKey(CipherKey: Text): SecretText
    var
        KeyLengthErr: Label 'The DocLX cipher key must be 32 bytes long.';
    begin
        if Utf8ByteCount(CipherKey) <> 32 then
            Error(KeyLengthErr);
        exit(CipherKey);
    end;

    [NonDebuggable]
    internal procedure Validate(HostName: Text; CipherKey: SecretText; CardNumber: Code[20]; LocationId: Integer; var Result: JsonObject)
    begin
        SendCouponRequest(HostName, _ValidatePathTok, BuildValidatePlaintext(CardNumber, LocationId), CipherKey, Result);
    end;

    [NonDebuggable]
    internal procedure Redeem(HostName: Text; CipherKey: SecretText; CardNumber: Code[20]; LocationId: Integer; ValidationTimeUtc: Text[30]; DeviceId: Code[20]; var Result: JsonObject)
    begin
        SendCouponRequest(HostName, _RedeemPathTok, BuildRedeemPlaintext(CardNumber, LocationId, ValidationTimeUtc, DeviceId), CipherKey, Result);
    end;

    internal procedure CheckReachability(HostName: Text): Text
    var
        Result: JsonObject;
        ProbeTok: Label 'healthcheck', Locked = true;
        ReachableMsg: Label 'DocLX at %1 answered the check. The service can be reached.', Comment = '%1 = DocLX host';
        CheckFailedErr: Label 'The check of DocLX at %1 failed: %2', Comment = '%1 = DocLX host, %2 = error text';
    begin
        CheckHostName(HostName);
        // Only DocLX answers an undecryptable validate request with its state JSON; any other web server gives 404 for that route.
        if not TrySendGet(StrSubstNo(_UrlTok, HostName, _ValidatePathTok, ProbeTok), Result) then
            Error(CheckFailedErr, HostName, GetLastErrorText());
        exit(StrSubstNo(ReachableMsg, HostName));
    end;

    internal procedure IsCallerInputError(ErrorText: Text): Boolean
    begin
        exit((ErrorText = _DeviceIdRequiredErr) or (ErrorText = _InvalidTimeErr) or (ErrorText = _PayloadLengthErr));
    end;

    local procedure BuildValidatePlaintext(CardNumber: Code[20]; LocationId: Integer) PlainJson: Text
    var
        Payload: JsonObject;
    begin
        Payload.Add('coupon_key', CardNumber);
        Payload.Add('location_id', LocationId);
        Payload.WriteTo(PlainJson);
    end;

    local procedure BuildRedeemPlaintext(CardNumber: Code[20]; LocationId: Integer; ValidationTimeUtc: Text[30]; DeviceId: Code[20]) PlainJson: Text
    var
        Payload: JsonObject;
        RedeemDate: JsonToken;
    begin
        if DeviceId = '' then
            Error(_DeviceIdRequiredErr);
        RedeemDate.ReadFrom(EpochSecondsText(ValidationTimeUtc));
        Payload.Add('coupon_key', CardNumber);
        Payload.Add('redeem_date', RedeemDate);
        Payload.Add('location_id', LocationId);
        Payload.Add('device_key', DeviceId);
        Payload.WriteTo(PlainJson);
    end;

    local procedure EpochSecondsText(IsoUtcText: Text) EpochText: Text
    var
        Instant: DateTime;
        Epoch: DateTime;
        Milliseconds: BigInteger;
        Fraction: Text;
    begin
        if not Evaluate(Instant, IsoUtcText, 9) then
            Error(_InvalidTimeErr);
        if Instant = 0DT then
            Error(_InvalidTimeErr);
        Evaluate(Epoch, '1970-01-01T00:00:00Z', 9);
        Milliseconds := Instant - Epoch;
        if Milliseconds < 0 then begin
            EpochText := '-';
            Milliseconds := -Milliseconds;
        end;
        EpochText += Format(Milliseconds div 1000, 0, 9);
        if Milliseconds mod 1000 = 0 then
            exit;
        Fraction := Format(Milliseconds mod 1000, 0, 9);
        Fraction := PadStr('', 3 - StrLen(Fraction), '0') + Fraction;
        EpochText += '.' + DelChr(Fraction, '>', '0');
    end;

    [NonDebuggable]
    local procedure SendCouponRequest(HostName: Text; Path: Text; PlainJson: Text; CipherKey: SecretText; var Result: JsonObject)
    var
        Base64Convert: Codeunit "Base64 Convert";
        Envelope: JsonObject;
        EnvelopeText: Text;
        IvText: Text;
    begin
        CheckHostName(HostName);
        IvText := NewIv();
        Envelope.Add('value', Encrypt(PlainJson, CipherKey, IvText));
        Envelope.Add('iv', Base64Convert.ToBase64(IvText));
        Envelope.WriteTo(EnvelopeText);
        SendGet(StrSubstNo(_UrlTok, HostName, Path, Base64Convert.ToBase64(EnvelopeText)), Result);
    end;

    [NonDebuggable]
    local procedure Encrypt(PlainJson: Text; CipherKey: SecretText; IvText: Text): Text
    var
        Rijndael: Codeunit "Rijndael Cryptography";
        Base64Convert: Codeunit "Base64 Convert";
        PadCount: Integer;
    begin
        // The DocLX function pads with zero characters to a multiple of 256 characters, then encodes UTF-8.
        PadCount := (256 - (StrLen(PlainJson) mod 256)) mod 256;
        if (Utf8ByteCount(PlainJson) + PadCount) mod 16 <> 0 then
            Error(_PayloadLengthErr);
        Rijndael.InitRijndaelProvider();
        Rijndael.SetBlockSize(128);
        Rijndael.SetCipherMode('CBC');
        Rijndael.SetPaddingMode('None');
        Rijndael.SetEncryptionData(Base64Convert.ToBase64(CipherKey), Base64Convert.ToBase64(IvText));
        exit(EncryptZeroPadded(Rijndael, PlainJson, PadCount));
    end;

#if BC27
    // BC27 has no EncryptBinaryData (it exists from BC 27.3): delete this branch when BC27 leaves the supported versions.
    [NonDebuggable]
    local procedure EncryptZeroPadded(var Rijndael: Codeunit "Rijndael Cryptography"; PlainJson: Text; PadCount: Integer): Text
    var
        Base64Convert: Codeunit "Base64 Convert";
    begin
        exit(Rijndael.Encrypt(PlainJson + Base64Convert.FromBase64(ZeroBytesBase64(PadCount))));
    end;

    local procedure ZeroBytesBase64(ByteCount: Integer) Base64: Text
    begin
        Base64 := PadStr('', (ByteCount div 3) * 4, 'A');
        case ByteCount mod 3 of
            1:
                Base64 += 'AA==';
            2:
                Base64 += 'AAA=';
        end;
    end;
#else
    [NonDebuggable]
    local procedure EncryptZeroPadded(var Rijndael: Codeunit "Rijndael Cryptography"; PlainJson: Text; PadCount: Integer): Text
    var
        Base64Convert: Codeunit "Base64 Convert";
        TempBlob: Codeunit "Temp Blob";
        PlainOutStream: OutStream;
        PlainInStream: InStream;
        Zero: Byte;
        i: Integer;
    begin
        TempBlob.CreateOutStream(PlainOutStream, TextEncoding::UTF8);
        PlainOutStream.WriteText(PlainJson);
        Zero := 0;
        for i := 1 to PadCount do
            PlainOutStream.Write(Zero);
        TempBlob.CreateInStream(PlainInStream);
        exit(Rijndael.EncryptBinaryData(Base64Convert.ToBase64(PlainInStream)));
    end;
#endif

    [NonDebuggable]
    local procedure Utf8ByteCount(Value: Text): Integer
    var
        TempBlob: Codeunit "Temp Blob";
        ValueOutStream: OutStream;
    begin
        TempBlob.CreateOutStream(ValueOutStream, TextEncoding::UTF8);
        ValueOutStream.WriteText(Value);
        exit(TempBlob.Length());
    end;

    local procedure NewIv(): Text
    begin
        // 16 lowercase hex characters, as the DocLX function makes them; the first 8 hex characters of a GUID are random.
        exit(CopyStr(GuidHex(), 1, 8) + CopyStr(GuidHex(), 1, 8));
    end;

    local procedure GuidHex(): Text
    begin
        exit(LowerCase(DelChr(Format(CreateGuid()), '=', '{}-')));
    end;

    local procedure CheckHostName(HostName: Text)
    var
        HostMissingErr: Label 'The DocLX host is not set up.';
    begin
        if HostName = '' then
            Error(HostMissingErr);
    end;

    [TryFunction]
    local procedure TrySendGet(Url: Text; var Result: JsonObject)
    begin
        SendGet(Url, Result);
    end;

    local procedure SendGet(Url: Text; var Result: JsonObject)
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        ResponseText: Text;
        State: JsonToken;
        StatusErr: Label '%1 - %2', Locked = true, Comment = '%1 = HTTP status code, %2 = HTTP reason phrase';
        NoAnswerErr: Label 'DocLX did not answer.';
        InvalidAnswerErr: Label 'DocLX sent an answer that is not valid.';
        InvalidHostErr: Label 'The DocLX host is not valid.';
    begin
        Request.Method('GET');
        if not Request.SetRequestUri(Url) then
            Error(InvalidHostErr);
        Client.Timeout(15000);
        if not Client.Send(Request, Response) then
            Error(NoAnswerErr);
        if not Response.IsSuccessStatusCode() then
            Error(StatusErr, Response.HttpStatusCode(), DelChr(Response.ReasonPhrase(), '=', '\"'));
        Response.Content().ReadAs(ResponseText);
        if not Result.ReadFrom(ResponseText) then
            Error(InvalidAnswerErr);
        if not Result.Get('state', State) then
            Error(InvalidAnswerErr);
        if not State.IsObject() then
            Error(InvalidAnswerErr);
    end;
}
