codeunit 85139 "NPR API Module Tests"
{
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    // [FEATURE] API module from NP Retail

    Subtype = Test;

    var
        _Initialized: Boolean;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GetPageKeyPKTest()
    var
        APIRequest: Codeunit "NPR API Request";
        Assert: Codeunit Assert;
        RecRef: RecordRef;
        SalesHeader: Record "Sales Header";
        RecRef2: RecordRef;
        PageKey: Text;
    begin
        // [GIVEN] Given a table with: PK key, key filters and ascending and some data.
        InitializeData();

        // [WHEN] When the page key is requested

        SalesHeader.SetFilter(SalesHeader."Document Type", '=%1', SalesHeader."Document Type"::Order);
        SalesHeader.FindSet();
        SalesHeader.Next();
        RecRef.GetTable(SalesHeader);
        PageKey := APIRequest.GetPageKey(RecRef);

        // [THEN] The next record in RecRef is equal to first in new record after applying pagination filter
        RecRef2.Open(Database::"Sales Header");
        APIRequest.ApplyPageKey(PageKey, RecRef2);
        RecRef2.Find('>');
        RecRef.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
        RecRef.Next();
        RecRef2.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GetPageKeyNonPKTest()
    var
        APIRequest: Codeunit "NPR API Request";
        Assert: Codeunit Assert;
        RecRef: RecordRef;
        SalesHeader: Record "Sales Header";
        Base64Convert: Codeunit "Base64 Convert";
        PageKey: Text;
        RecRef2: RecordRef;
    begin
        // [GIVEN] Given a table with: Non-PK key that contains all PK fields, key filters and ascending.
        InitializeData();

        // [WHEN] When the page key is requested
        SalesHeader.SetCurrentKey("No.", "Document Type");
        SalesHeader.SetFilter(SalesHeader."Document Type", '=%1', SalesHeader."Document Type"::Order);
        SalesHeader.FindSet();
        RecRef.GetTable(SalesHeader);
        PageKey := APIRequest.GetPageKey(RecRef);

        // [THEN] The next record in RecRef is equal to first in new record after applying pagination filter
        RecRef2.Open(Database::"Sales Header");
        APIRequest.ApplyPageKey(PageKey, RecRef2);
        RecRef2.Find('>');
        RecRef.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
        RecRef.Next();
        RecRef2.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GetPageKeyMixPKTest()
    var
        APIRequest: Codeunit "NPR API Request";
        Assert: Codeunit Assert;
        RecRef: RecordRef;
        SalesHeader: Record "Sales Header";
        PageKey: Text;
        RecRef2: REcordRef;
    begin
        // [GIVEN] Given a table with: Non-PK key that contains some PK fields, key filters and ascending.
        InitializeData();

        // [WHEN] When the page key is requested

#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23 OR BC24 OR BC25 OR BC26)
        SalesHeader.SetCurrentKey("Document Type", "Combine Shipments", "Sell-to Customer No.", "Bill-to Customer No.", "Currency Code", "EU 3-Party Trade", "Dimension Set ID", "Journal Templ. Name");
#ELSE
        SalesHeader.SetCurrentKey("Document Type", "Combine Shipments", "Bill-to Customer No.", "Currency Code", "EU 3-Party Trade", "Dimension Set ID", "Journal Templ. Name");
#ENDIF
        SalesHeader.SetFilter(SalesHeader."Document Type", '=%1', SalesHeader."Document Type"::Order);
        SalesHeader.FindSet();
        SalesHeader.SetFilter("Customer Price Group", '=%1', SalesHeader."Customer Price Group");
        SalesHeader.Next();
        RecRef.GetTable(SalesHeader);
        PageKey := APIRequest.GetPageKey(RecRef);

        // [THEN] The next record in RecRef is equal to first in new record after applying pagination filter
        RecRef2.Open(Database::"Sales Header");
        APIRequest.ApplyPageKey(PageKey, RecRef2);
        RecRef2.Find('>');
        RecRef.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
        RecRef.Next();
        RecRef2.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GetPageKeyMixPKDescendingTest()
    var
        APIRequest: Codeunit "NPR API Request";
        Assert: Codeunit Assert;
        RecRef: RecordRef;
        SalesHeader: Record "Sales Header";
        Base64Convert: Codeunit "Base64 Convert";
        PageKey: Text;
        RecRef2: REcordRef;
    begin
        // [GIVEN] Given a table with: Non-PK key that contains some PK fields, key filters and descending. 
        InitializeData();

        // [WHEN] When the page key is requested
#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23 OR BC24 OR BC25 OR BC26)
        SalesHeader.SetCurrentKey("Document Type", "Combine Shipments", "Sell-to Customer No.", "Bill-to Customer No.", "Currency Code", "EU 3-Party Trade", "Dimension Set ID", "Journal Templ. Name");
#ELSE
        SalesHeader.SetCurrentKey("Document Type", "Combine Shipments", "Bill-to Customer No.", "Currency Code", "EU 3-Party Trade", "Dimension Set ID", "Journal Templ. Name");
#ENDIF
        SalesHeader.SetFilter(SalesHeader."Document Type", '=%1', SalesHeader."Document Type"::Order);
        SalesHeader.Ascending(false);
        SalesHeader.FindSet();
        SalesHeader.SetFilter("Customer Price Group", '=%1', SalesHeader."Customer Price Group");
        SalesHeader.Next();
        RecRef.GetTable(SalesHeader);
        PageKey := APIRequest.GetPageKey(RecRef);

        // [THEN] The next record in RecRef is equal to first in new record after applying pagination filter
        RecRef2.Open(Database::"Sales Header");
        APIRequest.ApplyPageKey(PageKey, RecRef2);
        RecRef2.Find('>');
        RecRef.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
        RecRef.Next();
        RecRef2.Next();
        Assert.AreEqual(Format(RecRef, 0, 9), Format(RecRef2, 0, 9), 'Broken pagination filter');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HelloWorldSqlRoundtripBudget()
    var
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        Assert: Codeunit Assert;
        Response: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        SqlBefore: BigInteger;
        SqlAfter: BigInteger;
        SqlRoundtrips: BigInteger;
        MaxAllowedRoundtrips: BigInteger;
    begin
        // [SCENARIO] The helloworld API endpoint should use minimal SQL roundtrips
        // to catch regressions where someone adds DB reads to the generic hot path.

        // [GIVEN] API permissions are set up and cache is skipped
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR API HelloWorld');
        SelectLatestVersion();

        // [WHEN] We call the helloworld API and measure SQL roundtrips
        SqlBefore := SessionInformation.SqlStatementsExecuted();
        Response := LibraryAPI.CallApi('GET', '/helloworld', Response, QueryParams, Headers);
        SqlAfter := SessionInformation.SqlStatementsExecuted();
        SqlRoundtrips := SqlAfter - SqlBefore;

        // [THEN] The response is successful
        Assert.IsTrue(LibraryAPI.IsSuccessStatusCode(Response), 'HelloWorld API should return success');

        // [THEN] SQL roundtrips stay within budget
        MaxAllowedRoundtrips := 7;
        Assert.IsTrue(SqlRoundtrips <= MaxAllowedRoundtrips,
            StrSubstNo('HelloWorld API used %1 SQL roundtrips (max allowed: %2). If you intentionally added DB reads to the generic API path, increase this budget and document why.', SqlRoundtrips, MaxAllowedRoundtrips));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HasRowVersionKeyIsTrueWhenAKeyStartsWithRowVersion()
    var
        APIRequest: Codeunit "NPR API Request";
        Assert: Codeunit Assert;
        RecRef: RecordRef;
    begin
        // [SCENARIO] A table whose keys include one that starts with SystemRowVersion is reported as ready for sync mode.
        // [GIVEN] The Item table, which has such a key through a table extension
        RecRef.Open(Database::Item);

        // [WHEN] The table is checked for a row version key
        // [THEN] It reports that it has one
        Assert.IsTrue(APIRequest.HasRowVersionKey(RecRef), 'Item must report a SystemRowVersion key');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HasRowVersionKeyIsFalseWithoutSuchAKey()
    var
        APIRequest: Codeunit "NPR API Request";
        Assert: Codeunit Assert;
        RecRef: RecordRef;
    begin
        // [SCENARIO] A table without a key that starts with SystemRowVersion is reported as unavailable for sync mode, rather than raising an error.
        // [GIVEN] The NaviPartner API Key table, which has no such key
        RecRef.Open(Database::"NPR NaviPartner API Key");

        // [WHEN] The table is checked for a row version key
        // [THEN] It reports that it has none
        Assert.IsFalse(APIRequest.HasRowVersionKey(RecRef), 'The NaviPartner API Key table must not report a SystemRowVersion key');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TimeZoneHeader_EntraAppWithZone_IsOnSuccessAndNotFoundResponses()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        LibraryAPIBI: Codeunit "NPR Library - API BI";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Assert: Codeunit Assert;
        VoucherResponse: JsonObject;
        NotFoundResponse: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
    begin
        // [SCENARIO] Every NP API response to an Entra app with a Time Zone has the header x-npr-bc-time-zone with that zone, and the voucher dates in the body stay UTC text.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S12.a, S12.c: an Entra app with the zone Romance Standard Time, voucher API permissions, and a voucher with start 2026-12-01T23:00:00Z and end 9998-12-31T23:00:00Z
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR APIRetailVoucher');
        CreateApiVoucher(Voucher, '2026-12-01T23:00:00Z', '9998-12-31T23:00:00Z');
        LibraryTimeZone.SetSessionEntraAppTimeZone('Romance Standard Time');

        // [WHEN] The voucher is read by id, and a path that does not exist is requested
        SentryCapture.Start();
        VoucherResponse := LibraryAPI.CallApi('GET', '/voucher/' + Format(Voucher.SystemId, 0, 4).ToLower(), Body, QueryParams, Headers);
        NotFoundResponse := LibraryAPI.CallApi('GET', '/nprnosuchmodule', Body, QueryParams, Headers);
        SentryCapture.Stop();

        // [THEN] Both responses have the header with the zone as BC stores it, and the voucher body keeps the UTC dates
        Assert.AreEqual(200, LibraryAPIBI.GetStatusCode(VoucherResponse), 'S12.a: status of GET /voucher/{voucherId}');
        Assert.AreEqual('Romance Standard Time', GetResponseHeader(VoucherResponse, 'x-npr-bc-time-zone'), 'S12.a: x-npr-bc-time-zone header of GET /voucher/{voucherId}');
        Assert.AreEqual(Format(UtcMoment('2026-12-01T23:00:00Z'), 0, 9), GetVoucherBodyText(VoucherResponse, 'startingDate'), 'S12.a: startingDate in the voucher body');
        Assert.AreEqual(Format(UtcMoment('9998-12-31T23:00:00Z'), 0, 9), GetVoucherBodyText(VoucherResponse, 'endingDate'), 'S12.a: endingDate in the voucher body');
        Assert.AreEqual(404, LibraryAPIBI.GetStatusCode(NotFoundResponse), 'S12.c: status of a path that does not exist');
        Assert.AreEqual('Romance Standard Time', GetResponseHeader(NotFoundResponse, 'x-npr-bc-time-zone'), 'S12.c: x-npr-bc-time-zone header of the 404 response');
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TimeZoneHeader_EntraAppWithBlankZone_IsAbsent()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        LibraryAPIBI: Codeunit "NPR Library - API BI";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Assert: Codeunit Assert;
        Response: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        HeaderPresentLbl: Label 'S12.b: no x-npr-bc-time-zone header, value was ''%1''', Locked = true, Comment = '%1 = header value';
    begin
        // [SCENARIO] An NP API response to an Entra app with a blank Time Zone has no x-npr-bc-time-zone header.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S12.b: an Entra app row with a blank Time Zone, voucher API permissions, and a voucher
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR APIRetailVoucher');
        CreateApiVoucher(Voucher, '2026-12-01T23:00:00Z', '9998-12-31T23:00:00Z');
        LibraryTimeZone.SetSessionEntraAppTimeZone('');

        // [WHEN] The voucher is read by id
        SentryCapture.Start();
        Response := LibraryAPI.CallApi('GET', '/voucher/' + Format(Voucher.SystemId, 0, 4).ToLower(), Body, QueryParams, Headers);
        SentryCapture.Stop();

        // [THEN] The response has no x-npr-bc-time-zone header
        Assert.AreEqual(200, LibraryAPIBI.GetStatusCode(Response), 'S12.b: status of GET /voucher/{voucherId}');
        Assert.IsFalse(GetResponseHeaders(Response).Contains('x-npr-bc-time-zone'), StrSubstNo(HeaderPresentLbl, GetResponseHeader(Response, 'x-npr-bc-time-zone')));
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TimeZoneHeader_EntraAppZoneAndAPIKeyZone_IsEntraAppZone()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        LibraryAPIBI: Codeunit "NPR Library - API BI";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Assert: Codeunit Assert;
        Response: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
    begin
        // [SCENARIO] An NP API response to an Entra app with its own Time Zone, linked to an NP API key with another Time Zone, has the header x-npr-bc-time-zone with the Entra app zone.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] K1: an Entra app with the zone Romance Standard Time, linked to an NP API key with the zone Dateline Standard Time, voucher API permissions, and a voucher
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR APIRetailVoucher');
        CreateApiVoucher(Voucher, '2026-12-01T23:00:00Z', '9998-12-31T23:00:00Z');
        LibraryTimeZone.SetSessionEntraAppAndAPIKeyTimeZone('Romance Standard Time', 'Dateline Standard Time');

        // [WHEN] The voucher is read by id
        SentryCapture.Start();
        Response := LibraryAPI.CallApi('GET', '/voucher/' + Format(Voucher.SystemId, 0, 4).ToLower(), Body, QueryParams, Headers);
        SentryCapture.Stop();

        // [THEN] The response has the header with the Entra app zone, not the NP API key zone
        Assert.AreEqual(200, LibraryAPIBI.GetStatusCode(Response), 'K1: status of GET /voucher/{voucherId}');
        Assert.AreEqual('Romance Standard Time', GetResponseHeader(Response, 'x-npr-bc-time-zone'), 'K1: x-npr-bc-time-zone header is the Entra app zone Romance Standard Time, not the NP API key zone Dateline Standard Time');
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TimeZoneHeader_EntraAppBlankZoneAndAPIKeyZone_IsAPIKeyZone()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        LibraryAPIBI: Codeunit "NPR Library - API BI";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Assert: Codeunit Assert;
        Response: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
    begin
        // [SCENARIO] An NP API response to an Entra app with a blank Time Zone, linked to an NP API key with a Time Zone, has the header x-npr-bc-time-zone with the NP API key zone.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] K2: an Entra app with a blank zone, linked to an NP API key with the zone Romance Standard Time, an unlinked NP API key with the zone Dateline Standard Time, voucher API permissions, and a voucher
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR APIRetailVoucher');
        CreateApiVoucher(Voucher, '2026-12-01T23:00:00Z', '9998-12-31T23:00:00Z');
        LibraryTimeZone.SetSessionEntraAppAndAPIKeyTimeZone('', 'Romance Standard Time');
        LibraryTimeZone.InsertUnlinkedAPIKey('Dateline Standard Time');

        // [WHEN] The voucher is read by id
        SentryCapture.Start();
        Response := LibraryAPI.CallApi('GET', '/voucher/' + Format(Voucher.SystemId, 0, 4).ToLower(), Body, QueryParams, Headers);
        SentryCapture.Stop();

        // [THEN] The response has the header with the NP API key zone
        Assert.AreEqual(200, LibraryAPIBI.GetStatusCode(Response), 'K2: status of GET /voucher/{voucherId}');
        Assert.AreEqual('Romance Standard Time', GetResponseHeader(Response, 'x-npr-bc-time-zone'), 'K2: x-npr-bc-time-zone header is the NP API key zone Romance Standard Time when the Entra app zone is blank');
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TimeZoneHeader_EntraAppAndAPIKeyBlankZones_IsAbsent()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        LibraryAPIBI: Codeunit "NPR Library - API BI";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Assert: Codeunit Assert;
        Response: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        HeaderPresentLbl: Label 'K3: no x-npr-bc-time-zone header when the Entra app zone and the NP API key zone are blank, value was ''%1''', Locked = true, Comment = '%1 = header value';
    begin
        // [SCENARIO] An NP API response to an Entra app with a blank Time Zone, linked to an NP API key with a blank Time Zone, has no x-npr-bc-time-zone header.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] K3: an Entra app with a blank zone, linked to an NP API key with a blank zone, voucher API permissions, and a voucher
        LibraryAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR APIRetailVoucher');
        CreateApiVoucher(Voucher, '2026-12-01T23:00:00Z', '9998-12-31T23:00:00Z');
        LibraryTimeZone.SetSessionEntraAppAndAPIKeyTimeZone('', '');

        // [WHEN] The voucher is read by id
        SentryCapture.Start();
        Response := LibraryAPI.CallApi('GET', '/voucher/' + Format(Voucher.SystemId, 0, 4).ToLower(), Body, QueryParams, Headers);
        SentryCapture.Stop();

        // [THEN] The response has no x-npr-bc-time-zone header
        Assert.AreEqual(200, LibraryAPIBI.GetStatusCode(Response), 'K3: status of GET /voucher/{voucherId}');
        Assert.IsFalse(GetResponseHeaders(Response).Contains('x-npr-bc-time-zone'), StrSubstNo(HeaderPresentLbl, GetResponseHeader(Response, 'x-npr-bc-time-zone')));
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    local procedure CreateApiVoucher(var Voucher: Record "NPR NpRv Voucher"; StartingDateText: Text; EndingDateText: Text)
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        LibraryUtility: Codeunit "Library - Utility";
    begin
        VoucherType.Init();
        VoucherType.Code := LibraryUtility.GenerateRandomCode20(VoucherType.FieldNo(Code), Database::"NPR NpRv Voucher Type");
        VoucherType.Description := VoucherType.Code;
        VoucherType.Insert();

        Voucher.Init();
        Voucher."No." := LibraryUtility.GenerateRandomCode20(Voucher.FieldNo("No."), Database::"NPR NpRv Voucher");
        Voucher."Voucher Type" := VoucherType.Code;
        Voucher."Reference No." := CopyStr(DelChr(Format(CreateGuid()), '=', '{}-'), 1, 20);
        Voucher."Starting Date" := UtcMoment(StartingDateText);
        Voucher."Ending Date" := UtcMoment(EndingDateText);
        Voucher."Allow Top-up" := true;
        Voucher.Insert(true);
    end;

    local procedure GetResponseHeaders(Response: JsonObject): JsonObject
    var
        JToken: JsonToken;
        NoHeaders: JsonObject;
    begin
        if not Response.Get('headers', JToken) then
            exit(NoHeaders);
        exit(JToken.AsObject());
    end;

    local procedure GetResponseHeader(Response: JsonObject; HeaderName: Text): Text
    var
        JToken: JsonToken;
    begin
        if not GetResponseHeaders(Response).Get(HeaderName, JToken) then
            exit('');
        exit(JToken.AsValue().AsText());
    end;

    local procedure GetVoucherBodyText(Response: JsonObject; PropertyName: Text): Text
    var
        LibraryAPI: Codeunit "NPR Library - NPRetail API";
        JToken: JsonToken;
    begin
        if not LibraryAPI.GetResponseBody(Response).SelectToken('voucher.' + PropertyName, JToken) then
            exit('');
        exit(JToken.AsValue().AsText());
    end;

    local procedure UtcMoment(IsoText: Text) Result: DateTime
    begin
        Evaluate(Result, IsoText, 9);
    end;

    local procedure InitializeData()
    var
        LibrarySales: Codeunit "Library - Sales";
        SalesHeader: REcord "Sales Header";
    begin
        if _Initialized then
            exit;

        _Initialized := true;

        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::Invoice, '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Credit Memo", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Return Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Return Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Return Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Credit Memo", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Credit Memo", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Order", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Credit Memo", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::"Credit Memo", '');
        Clear(SalesHeader);
        LibrarySales.CreateSalesHeader(SalesHeader, Enum::"Sales Document Type"::Invoice, '');
        Clear(SalesHeader);
    end;
#endif
}
