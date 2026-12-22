codeunit 85715 "NPR SE CC Receipt Id Tests"
{
    // [FEATURE] COM-1973: the CleanCash receipt id (Skatteverket "Löpnummer") has at most 12 digits, so longer numbers must be rejected instead of truncated
    Subtype = Test;

    var
        _CleanCashSetup: Record "NPR CleanCash Setup";
        _Item: Record Item;
        _POSPaymentMethod: Record "NPR POS Payment Method";
        _POSMockUnit: Record "NPR POS Unit";
        _POSUnit: Record "NPR POS Unit";
        _Salesperson: Record "Salesperson/Purchaser";
        _Assert: Codeunit Assert;
        _LibraryUtility: Codeunit "Library - Utility";
        _POSSession: Codeunit "NPR POS Session";
        _POSInitialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupRejectsNoSeriesWithNumbersLongerThanTwelve()
    var
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] A number series whose numbers do not fit the receipt id cannot be set up

        // [GIVEN] A CleanCash setup and a number series with 13 character numbers
        Initialize();
        NoSeriesCode := CreateNoSeries('1234567890121', '1234567899999');

        // [WHEN] The series is assigned to the setup
        asserterror _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The assignment fails and names the number that does not fit
        _Assert.ExpectedError('1234567890121');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupAcceptsNoSeriesWithTwelveDigitNumbers()
    var
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] A number series with numbers of exactly 12 digits can be set up

        // [GIVEN] A CleanCash setup and a number series with 12 digit numbers
        Initialize();
        NoSeriesCode := CreateNoSeries('000000000001', '999999999999');

        // [WHEN] The series is assigned to the setup
        _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The series is kept
        _Assert.AreEqual(NoSeriesCode, _CleanCashSetup."CleanCash No. Series", 'CleanCash No. Series');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptWithNumberLongerThanTwelveIsRejected()
    var
        POSEntry: Record "NPR POS Entry";
        CleanCashReceiptMsg: Codeunit "NPR CleanCash Receipt Msg.";
        EntryNo: Integer;
    begin
        // [SCENARIO] Two receipts must never share a truncated receipt id: a sale whose next number is too long is rejected

        // [GIVEN] A setup whose number series was changed to 13 character numbers after it was assigned
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('1234567890121', '1234567899999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale
        POSEntry := CreatePOSEntryWithSale(100);

        // [WHEN] The CleanCash receipt is created
        asserterror CleanCashReceiptMsg.CreateRequest(POSEntry, Enum::"NPR CleanCash Request Type"::RegisterSalesReceipt, EntryNo);

        // [THEN] It fails and names the number instead of storing it truncated
        _Assert.ExpectedError('1234567890121');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptKeepsTwelveDigitNumber()
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
        POSEntry: Record "NPR POS Entry";
        CleanCashReceiptMsg: Codeunit "NPR CleanCash Receipt Msg.";
        EntryNo: Integer;
    begin
        // [SCENARIO] A 12 digit number is used as the receipt id unchanged

        // [GIVEN] A setup with a 12 digit number series and a POS sale
        Initialize();
        _CleanCashSetup.Validate("CleanCash No. Series", CreateNoSeries('123456789012', '999999999999'));
        _CleanCashSetup.Modify();
        POSEntry := CreatePOSEntryWithSale(100);

        // [WHEN] The CleanCash receipt is created
        _Assert.IsTrue(CleanCashReceiptMsg.CreateRequest(POSEntry, Enum::"NPR CleanCash Request Type"::RegisterSalesReceipt, EntryNo), 'CreateRequest');

        // [THEN] The receipt id is the full number
        CleanCashTransRequest.Get(EntryNo);
        _Assert.AreEqual('123456789012', CleanCashTransRequest."Receipt Id", 'Receipt Id');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupIgnoresClosedNoSeriesLinesWithLongNumbers()
    var
        NoSeriesLine: Record "No. Series Line";
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] A closed line with long numbers does not block a series whose open line fits the receipt id

        // [GIVEN] A number series with a closed 13 character line and an open 12 digit line
        Initialize();
        NoSeriesCode := CreateNoSeries('1234567890121', '1234567899999');
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine.Open := false;
        NoSeriesLine.Modify();
        _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeriesCode, '000000000001', '999999999999');

        // [WHEN] The series is assigned to the setup
        _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The series is kept
        _Assert.AreEqual(NoSeriesCode, _CleanCashSetup."CleanCash No. Series", 'CleanCash No. Series');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginIsBlockedWhenNoSeriesHasNumbersLongerThanTwelve()
    var
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A setup that already holds a too long series is caught when the POS opens, before any sale is taken

        // [GIVEN] A setup whose number series has 13 character numbers
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('1234567890121', '1234567899999');
        _CleanCashSetup.Modify();

        // [WHEN] The POS unit logs in
        asserterror CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] Login fails and names the number that does not fit
        _Assert.ExpectedError('1234567890121');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupRejectsNoSeriesWithEndingNoLongerThanTwelve()
    var
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] A number series that would run past 12 characters cannot be set up, even if its first numbers fit

        // [GIVEN] A CleanCash setup and a number series from 12 digits to 13 digits
        Initialize();
        NoSeriesCode := CreateNoSeries('000000000001', '1234567890123');

        // [WHEN] The series is assigned to the setup
        asserterror _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The assignment fails and names the ending number
        _Assert.ExpectedError('1234567890123');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginAllowedWhenNextNoFitsButEndingNoIsLonger()
    var
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] An existing setup whose next receipt id still fits is not blocked at login because of a long ending number

        // [GIVEN] A setup whose number series runs from 12 digits to 13 digits
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '1234567890123');
        _CleanCashSetup.Modify();

        // [WHEN] The POS unit logs in
        CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginIsBlockedWhenNextNoGrowsPastTwelve()
    var
        NoSeriesLine: Record "No. Series Line";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A series without an ending number whose next number gets a 13th digit is caught at login

        // [GIVEN] A setup whose open ended number series has used 999999999999
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('999999999990', '999999999999');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Ending No." := '';
        NoSeriesLine."Last No. Used" := '999999999999';
        NoSeriesLine.Modify();

        // [WHEN] The POS unit logs in
        asserterror CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] Login fails and names the next number
        _Assert.ExpectedError('1000000000000');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginIgnoresNoSeriesLinesNotInUseToday()
    var
        NoSeriesLine: Record "No. Series Line";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] Open lines that are replaced by a newer line or start in the future do not block login

        // [GIVEN] A number series with an old 13 character line, a current 12 digit line and a future 13 character line
        Initialize();
        NoSeriesCode := CreateNoSeries('1234567890121', '1234567899999');
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Starting Date" := CalcDate('<-1Y>', Today());
        NoSeriesLine.Modify();
        _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeriesCode, '000000000001', '999999999999');
        NoSeriesLine."Starting Date" := CalcDate('<-1D>', Today());
        NoSeriesLine.Modify();
        _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeriesCode, '2234567890121', '2234567899999');
        NoSeriesLine."Starting Date" := CalcDate('<+1M>', Today());
        NoSeriesLine.Modify();
        _CleanCashSetup."CleanCash No. Series" := NoSeriesCode;
        _CleanCashSetup.Modify();

        // [WHEN] The POS unit logs in
        CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleIsBlockedWhenNextReceiptIdIsLongerThanTwelve()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A series that grows past 12 characters during a session stops the sale before it is committed, instead of leaving a sale that is never registered in the control unit

        // [GIVEN] A setup whose open ended number series has used 999999999999
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesAfterLastNoUsed('999999999999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the next number
        _Assert.ExpectedError('1000000000000');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleIsBlockedWhenSecondReceiptIdIsLongerThanTwelve()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A sale with sold and returned items takes two receipt ids, a sales receipt and a return receipt, so both must fit

        // [GIVEN] A setup whose open ended number series has used 999999999998
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesAfterLastNoUsed('999999999998');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the second number
        _Assert.ExpectedError('1000000000000');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleIsAllowedWhenTheReceiptIdFits()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] The last 12 digit number can still be used by a sale that takes one receipt id

        // [GIVEN] A setup whose open ended number series has used 999999999998
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesAfterLastNoUsed('999999999998');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupRejectsFutureNoSeriesLineWithEndingNoLongerThanTwelve()
    var
        NoSeriesLine: Record "No. Series Line";
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] A line that takes over later, for example next year's line, must fit the receipt id too

        // [GIVEN] A number series with a current 12 digit line and a future line that runs to 13 characters
        Initialize();
        NoSeriesCode := CreateNoSeries('000000000001', '999999999999');
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Starting Date" := CalcDate('<-1D>', Today());
        NoSeriesLine.Modify();
        _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeriesCode, '000000000001', '2234567890121');
        NoSeriesLine."Starting Date" := CalcDate('<+1M>', Today());
        NoSeriesLine.Modify();

        // [WHEN] The series is assigned to the setup
        asserterror _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The assignment fails and names the future line's ending number
        _Assert.ExpectedError('2234567890121');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupIgnoresOpenNoSeriesLinesReplacedByTheCurrentLine()
    var
        NoSeriesLine: Record "No. Series Line";
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] An old line that is still open but was replaced by a newer line is never used again, so it does not block the setup

        // [GIVEN] A number series with an old open 13 character line and a current 12 digit line
        Initialize();
        NoSeriesCode := CreateNoSeries('1234567890121', '1234567899999');
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Starting Date" := CalcDate('<-1Y>', Today());
        NoSeriesLine.Modify();
        _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeriesCode, '000000000001', '999999999999');
        NoSeriesLine."Starting Date" := CalcDate('<-1D>', Today());
        NoSeriesLine.Modify();

        // [WHEN] The series is assigned to the setup
        _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The series is kept
        _Assert.AreEqual(NoSeriesCode, _CleanCashSetup."CleanCash No. Series", 'CleanCash No. Series');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleUsesTheIncrementOfTheNoSeriesLine()
    var
        NoSeriesLine: Record "No. Series Line";
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A series that counts in steps of 10 reaches 13 characters sooner, and the check must use that step

        // [GIVEN] A setup whose open ended number series counts in steps of 10 and has used 999999999990
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesAfterLastNoUsed('999999999990');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Increment-by No." := 10;
        NoSeriesLine.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the next number, 10 after the last one used
        _Assert.ExpectedError('1000000000000');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleOnUnusedNoSeriesChecksBothReceiptIds()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] On a series that was never used, the first receipt takes the Starting No. and a return receipt in the same sale takes the number after it

        // [GIVEN] A setup whose unused open ended number series starts at 999999999999
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateUnusedOpenEndedNoSeries('999999999999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the second number
        _Assert.ExpectedError('1000000000000');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOnUnusedNoSeriesAllowsTheStartingNo()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] On a series that was never used, a sale that takes one receipt id gets the Starting No., which still fits

        // [GIVEN] A setup whose unused open ended number series starts at 999999999999
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateUnusedOpenEndedNoSeries('999999999999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RefundWithTwoNegativeGroupsGetsTwoReturnRequests()
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
        CleanCashTransVAT: Record "NPR CleanCash Trans. VAT";
        POSEntry: Record "NPR POS Entry";
        CleanCashXCCSPProtocol: Codeunit "NPR CleanCash XCCSP Protocol";
        ReturnRequestEntryNo: Integer;
        SalesRequestEntryNo: Integer;
    begin
        // [SCENARIO] A refund of a returned item together with a positive quantity line with a negative amount, for example a shipping credit, has two receipt groups that both total below zero. Each group needs its own return request, otherwise the sale ends without a CleanCash control code

        // [GIVEN] A setup with a 12 digit number series
        Initialize();
        _CleanCashSetup.Validate("CleanCash No. Series", CreateNoSeries('000000000001', '999999999999'));
        _CleanCashSetup.Modify();

        // [GIVEN] A POS entry with a returned item of -100 and a positive quantity credit line of -20
        POSEntry := CreatePOSEntry();
        AddPOSEntrySalesLine(POSEntry, -1, -100);
        AddPOSEntrySalesLine(POSEntry, 1, -20);

        // [WHEN] The requests of both groups are created, before either is sent
        CleanCashXCCSPProtocol.CreateReceiptRequests(POSEntry, SalesRequestEntryNo, ReturnRequestEntryNo);

        // [THEN] Each group has its own request
        _Assert.AreNotEqual(0, SalesRequestEntryNo, 'Request for the positive quantity group');
        _Assert.AreNotEqual(0, ReturnRequestEntryNo, 'Request for the negative quantity group');
        _Assert.AreNotEqual(SalesRequestEntryNo, ReturnRequestEntryNo, 'Each group must get its own request');

        // [THEN] Both are normal return requests with their own totals and VAT lines
        CleanCashTransRequest.SetRange("POS Entry No.", POSEntry."Entry No.");
        CleanCashTransRequest.SetRange("Request Type", CleanCashTransRequest."Request Type"::RegisterReturnReceipt);
        CleanCashTransRequest.SetRange("Receipt Type", CleanCashTransRequest."Receipt Type"::normal);
        _Assert.RecordCount(CleanCashTransRequest, 2);
        CleanCashTransRequest.SetRange("Receipt Total", -100);
        _Assert.RecordCount(CleanCashTransRequest, 1);
        CleanCashTransRequest.SetRange("Receipt Total", -20);
        _Assert.RecordCount(CleanCashTransRequest, 1);

        CleanCashTransRequest.SetRange("Receipt Total");
        CleanCashTransRequest.FindSet();
        repeat
            CleanCashTransVAT.SetRange("Request Entry No.", CleanCashTransRequest."Entry No.");
            _Assert.RecordIsNotEmpty(CleanCashTransVAT);
        until CleanCashTransRequest.Next() = 0;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FailedRequestIsReusedWithFreshVATLines()
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
        CleanCashTransVAT: Record "NPR CleanCash Trans. VAT";
        POSEntry: Record "NPR POS Entry";
        CleanCashReceiptMsg: Codeunit "NPR CleanCash Receipt Msg.";
        FirstEntryNo: Integer;
        SecondEntryNo: Integer;
    begin
        // [SCENARIO] A request that failed to send is reused when the receipt is created again, and its VAT lines are replaced instead of inserted a second time

        // [GIVEN] A setup with a 12 digit number series and a POS sale of 100
        Initialize();
        _CleanCashSetup.Validate("CleanCash No. Series", CreateNoSeries('000000000001', '999999999999'));
        _CleanCashSetup.Modify();
        POSEntry := CreatePOSEntryWithSale(100);

        // [GIVEN] A sales request for the sale that failed to send
        CleanCashReceiptMsg.CreateRequest(POSEntry, Enum::"NPR CleanCash Request Type"::RegisterSalesReceipt, FirstEntryNo);
        CleanCashTransRequest.Get(FirstEntryNo);
        CleanCashTransRequest."Request Send Status" := CleanCashTransRequest."Request Send Status"::FAILED;
        CleanCashTransRequest.Modify();

        // [WHEN] The sales request is created again
        _Assert.IsTrue(CleanCashReceiptMsg.CreateRequest(POSEntry, Enum::"NPR CleanCash Request Type"::RegisterSalesReceipt, SecondEntryNo), 'CreateRequest');

        // [THEN] The failed request is reused, is pending again and has one VAT line
        _Assert.AreEqual(FirstEntryNo, SecondEntryNo, 'The failed request must be reused');
        CleanCashTransRequest.Get(SecondEntryNo);
        _Assert.AreEqual(CleanCashTransRequest."Request Send Status"::PENDING, CleanCashTransRequest."Request Send Status", 'Request Send Status');
        CleanCashTransVAT.SetRange("Request Entry No.", SecondEntryNo);
        _Assert.RecordCount(CleanCashTransVAT, 1);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptVATAddsUpLinesWithTheSameVATPercentage()
    var
        CleanCashTransVAT: Record "NPR CleanCash Trans. VAT";
        POSEntry: Record "NPR POS Entry";
        CleanCashReceiptMsg: Codeunit "NPR CleanCash Receipt Msg.";
        EntryNo: Integer;
    begin
        // [SCENARIO] The control unit gets the VAT of every line of a VAT class, not only the VAT of the last line

        // [GIVEN] A setup with a 12 digit number series
        Initialize();
        _CleanCashSetup.Validate("CleanCash No. Series", CreateNoSeries('000000000001', '999999999999'));
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with two 25 % lines of 100 and 50, so VAT of 20 and 10
        POSEntry := CreatePOSEntry();
        AddPOSEntrySalesLine(POSEntry, 1, 100);
        AddPOSEntrySalesLine(POSEntry, 1, 50);

        // [WHEN] The CleanCash receipt is created
        CleanCashReceiptMsg.CreateRequest(POSEntry, Enum::"NPR CleanCash Request Type"::RegisterSalesReceipt, EntryNo);

        // [THEN] The 25 % VAT class holds the VAT of both lines
        CleanCashTransVAT.SetRange("Request Entry No.", EntryNo);
        _Assert.RecordCount(CleanCashTransVAT, 1);
        CleanCashTransVAT.FindFirst();
        _Assert.AreEqual(30, CleanCashTransVAT.Amount, 'Net VAT Amount');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleIsBlockedWhenTheNoSeriesHasNoOpenLine()
    var
        NoSeriesLine: Record "No. Series Line";
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A series that has run out has no open line, so the sale is stopped before it is committed instead of ending without a receipt id

        // [GIVEN] A setup whose number series line is used up and closed
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '000000000010');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := '000000000010';
        NoSeriesLine.Open := false;
        NoSeriesLine.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the number series
        _Assert.ExpectedError(_CleanCashSetup."CleanCash No. Series");
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleIsBlockedWhenOnlyOneNumberIsLeft()
    var
        NoSeriesLine: Record "No. Series Line";
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A sale with sold and returned items takes two receipt ids, so it is stopped when the line has only one number left

        // [GIVEN] A setup whose number series line ends at 000000000010 and has used 000000000009
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '000000000010');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := '000000000009';
        NoSeriesLine.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the ending number
        _Assert.ExpectedError('000000000010');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfOneItemIsAllowedWhenOnlyTheEndingNoIsLeft()
    var
        NoSeriesLine: Record "No. Series Line";
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A sale that takes one receipt id can still use the Ending No. of the number series line
        // Own test because asserterror rolls back everything not committed, so a check after it would run without the fixture

        // [GIVEN] A setup whose number series line ends at 000000000010 and has used 000000000009
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '000000000010');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := '000000000009';
        NoSeriesLine.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised, the Ending No. is still available
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleContinuesOnTheNextLineOfTheSameDate()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] BC takes the next open line with the same Starting Date when a line runs out, so a mixed sale is not blocked when the current line has only one number left

        // [GIVEN] A number series line that has one number left, 000000000010, and a second open line with the same Starting Date that starts at 000000000011
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLine('000000000011', '000000000999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised, the second receipt id comes from the next line
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleIsBlockedWhenTheNextLineOfTheSameDateIsLongerThanTwelve()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] When the second receipt id comes from the next line with the same Starting Date, that line's numbers must fit too

        // [GIVEN] A number series line that has one number left, and a second open line with the same Starting Date that starts at 0000000000011
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLine('0000000000011', '0000000000999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the Starting No. of the next line
        _Assert.ExpectedError('0000000000011');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleIsBlockedWhenTheOpenLineIsUsedUpAndTheNextLineOfTheSameDateIsOpen()
    var
        NoSeriesLine: Record "No. Series Line";
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] BC keeps taking numbers from the first open line, so a line that has used its Ending No. but is still open makes the next number fail, even when another open line with the same Starting Date exists

        // [GIVEN] A number series line that has used its Ending No. 000000000010 and is still open, and a second open line with the same Starting Date
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLine('000000000011', '000000000999');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := '000000000010';
        NoSeriesLine.Modify();

        // [GIVEN] A POS sale with one sold item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the Ending No. of the used up line
        _Assert.ExpectedError('000000000010');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleContinuesOnTheNextLineOfTheSameDateWithALowerLineNo()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] BC takes the lines of the same Starting Date in Starting No. order, not in Line No. order, so the next line can have a lower Line No. than the current one

        // [GIVEN] A number series line 000000000011..000000000999 with the lower Line No., and a line 000000000001..000000000010 with the higher Line No. that has one number left, both with the same Starting Date
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLineFirst('000000000011', '000000000999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised, the second receipt id comes from the line with the lower Line No.
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleIsBlockedWhenTheNextLineOfTheSameDateWithALowerLineNoIsLongerThanTwelve()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] The next line of the same Starting Date is checked for length also when it has a lower Line No. than the current line

        // [GIVEN] A number series line 1000000000011..1000000000999 with the lower Line No., and a line 000000000001..000000000010 with the higher Line No. that has one number left, both with the same Starting Date
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLineFirst('1000000000011', '1000000000999');
        _CleanCashSetup.Modify();

        // [GIVEN] A POS sale with a sold and a returned item
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails and names the Starting No. of the next line
        _Assert.ExpectedError('1000000000011');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptIdsOfMixedSaleMatchTheEndSaleCheckOnTheNextLineOfTheSameDate()
    begin
        // [SCENARIO] The end-sale check copies the BC rules for moving to the next No. Series line, so the receipt ids that BC hands out must be the ones the check expected

        // [GIVEN] A number series line that has one number left, 000000000010, and a second open line with the same Starting Date and a higher Line No. that starts at 000000000011
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLine('000000000011', '000000000999');
        _CleanCashSetup.Modify();

        // [WHEN] The requests of a POS entry with a sold and a returned item are created
        // [THEN] The sales request gets 000000000010 and the return request 000000000011
        AssertReceiptIdsOfMixedPOSEntry('000000000010', '000000000011');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptIdsOfMixedSaleMatchTheEndSaleCheckOnTheNextLineOfTheSameDateWithALowerLineNo()
    begin
        // [SCENARIO] BC takes the next line of the same Starting Date in Starting No. order, and the receipt ids must match what the end-sale check expected also when that line has a lower Line No.

        // [GIVEN] A number series line 000000000011..000000000999 with the lower Line No., and a line 000000000001..000000000010 with the higher Line No. that has one number left, both with the same Starting Date
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesWithSameDateContinuationLineFirst('000000000011', '000000000999');
        _CleanCashSetup.Modify();

        // [WHEN] The requests of a POS entry with a sold and a returned item are created
        // [THEN] The sales request gets 000000000010 and the return request 000000000011
        AssertReceiptIdsOfMixedPOSEntry('000000000010', '000000000011');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptPrintsTheControlCodesOfBothReturnRequests()
    var
        LinePrintMgt: Codeunit "NPR RP Line Print Mgt.";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
        RetailPrintHandler: Codeunit "NPR Retail Print Handler";
        Base64: Codeunit "Base64 Convert";
        POSEntry: Record "NPR POS Entry";
        TempPrinterDeviceSettings: Record "NPR Printer Device Settings" temporary;
        PrintJob: Text;
    begin
        // [SCENARIO] A refund with two receipt groups that both total below zero is registered as two return receipts, so the printed receipt must carry the control code of both

        // [GIVEN] A POS entry with two completed return requests
        Initialize();
        POSEntry := CreatePOSEntry();
        InsertCompletedRequest(POSEntry, "NPR CleanCash Request Type"::RegisterReturnReceipt, '000000000101', 'FIRSTRETURNCONTROLCODE');
        InsertCompletedRequest(POSEntry, "NPR CleanCash Request Type"::RegisterReturnReceipt, '000000000102', 'SECONDRETURNCONTROLCODE');

        // [WHEN] The CleanCash part of the receipt is printed, with the font and column layout a receipt template sets
        LinePrintMgt.SetFont('A11');
        LinePrintMgt.SetTwoColumnDistribution(0.5, 0.5);
        CleanCashWrapper.PrintCleanCash(LinePrintMgt, POSEntry);
        BindSubscription(RetailPrintHandler);
        LinePrintMgt.ProcessBuffer(0, Enum::"NPR Line Printer Device"::Epson, TempPrinterDeviceSettings);
        UnbindSubscription(RetailPrintHandler);
        PrintJob := Base64.FromBase64(RetailPrintHandler.GetPrintJobBase64());

        // [THEN] Both receipt ids and both control codes are printed
        _Assert.IsTrue(StrPos(PrintJob, '000000000101') > 0, 'The receipt id of the first return request must be printed');
        _Assert.IsTrue(StrPos(PrintJob, 'FIRSTRETURNCONTROLCODE') > 0, 'The control code of the first return request must be printed');
        _Assert.IsTrue(StrPos(PrintJob, '000000000102') > 0, 'The receipt id of the second return request must be printed');
        _Assert.IsTrue(StrPos(PrintJob, 'SECONDRETURNCONTROLCODE') > 0, 'The control code of the second return request must be printed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfItemAndPayoutIsAllowedWhenOnlyOneNumberIsLeft()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A payout becomes a Payout line on the POS entry, which CleanCash does not register, so it does not take a receipt id

        // [GIVEN] A number series line that has one number left
        InitializeWithOneNumberLeft();

        // [GIVEN] A POS sale with a sold item and a payout with the opposite quantity sign
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLineOfType(SaleHeader, "NPR POS Sale Line Type"::"GL Payment", "General Posting Type"::Purchase, -1, -50);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised, only the item takes a receipt id
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfCustomerDepositIsAllowedWhenTheNoSeriesIsUsedUp()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A customer deposit becomes a Customer line on the POS entry, which CleanCash does not register, so a deposit-only sale needs no receipt id

        // [GIVEN] A number series line that has used its Ending No. and is still open
        InitializeWithOneNumberLeft();
        SetLastNoUsed(_CleanCashSetup."CleanCash No. Series", '000000000010');

        // [GIVEN] A POS sale with only a customer deposit
        SaleHeader := CreatePOSSale();
        AddPOSSaleLineOfType(SaleHeader, "NPR POS Sale Line Type"::"Customer Deposit", "General Posting Type"::" ", 1, 100);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleOfMixedSaleWithAZeroTotalReturnGroupIsAllowedWhenOnlyOneNumberIsLeft()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] CleanCash does not register a group whose total is zero, so it does not take a receipt id

        // [GIVEN] A number series line that has one number left
        InitializeWithOneNumberLeft();

        // [GIVEN] A POS sale with a sold item and a returned item with a zero amount
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLineOfType(SaleHeader, "NPR POS Sale Line Type"::Item, "General Posting Type"::" ", -1, 0);

        // [WHEN] The sale is ended
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] No error is raised, only the sold item takes a receipt id
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleWithARoundingLineIsBlockedWhenTheRoundingTakesASecondReceiptId()
    var
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A rounding line gets the opposite sign on the POS entry, so a positive rounding line on a sale lands in the return group and takes its own receipt id

        // [GIVEN] A number series line that has one number left
        InitializeWithOneNumberLeft();

        // [GIVEN] A POS sale with a sold item and a rounding line with a positive quantity
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLineOfType(SaleHeader, "NPR POS Sale Line Type"::Rounding, "General Posting Type"::" ", 1, 0.4);

        // [WHEN] The sale is ended
        asserterror CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        // [THEN] Ending the sale fails, two receipt ids are needed and only one is left
        _Assert.ExpectedError('000000000011');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SetupRejectsNoSeriesWithNumbersThatAreNotOnlyDigits()
    var
        NoSeriesCode: Code[20];
    begin
        // [SCENARIO] The receipt id (Skatteverket "Löpnummer") can only contain digits, so a number series with letters cannot be set up

        // [GIVEN] A CleanCash setup and a number series with 12 character numbers that start with a letter
        Initialize();
        NoSeriesCode := CreateNoSeries('K00000000001', 'K00000000999');

        // [WHEN] The series is assigned to the setup
        asserterror _CleanCashSetup.Validate("CleanCash No. Series", NoSeriesCode);

        // [THEN] The assignment fails and names the number that is not only digits
        _Assert.ExpectedError('K00000000001');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginIsAllowedWhenTheNoSeriesHasNumbersThatAreNotOnlyDigits()
    var
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] Only the setup rejects numbers with letters, an existing setup that uses them is not blocked at login

        // [GIVEN] A setup whose number series has 12 character numbers that start with a letter
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('K00000000001', 'K00000000999');
        _CleanCashSetup.Modify();

        // [WHEN] The POS unit logs in
        CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] No error is raised
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginIsBlockedWhenTheNoSeriesHasNoOpenLine()
    var
        NoSeriesLine: Record "No. Series Line";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A series that has run out is caught when the POS opens, instead of on every sale after it is paid

        // [GIVEN] A setup whose number series line is used up and closed
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '000000000010');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := '000000000010';
        NoSeriesLine.Open := false;
        NoSeriesLine.Modify();

        // [WHEN] The POS unit logs in
        asserterror CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] Login fails and names the number series
        _Assert.ExpectedError(_CleanCashSetup."CleanCash No. Series");
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSLoginIsBlockedWhenTheLastNumberIsUsed()
    var
        NoSeriesLine: Record "No. Series Line";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
    begin
        // [SCENARIO] A line whose last number is used but that is still open has no number left for the next sale

        // [GIVEN] A setup whose open number series line has used its Ending No. 000000000010
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '000000000010');
        _CleanCashSetup.Modify();
        NoSeriesLine.SetRange("Series Code", _CleanCashSetup."CleanCash No. Series");
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := '000000000010';
        NoSeriesLine.Modify();

        // [WHEN] The POS unit logs in
        asserterror CleanCashWrapper.CheckCleanCashSetupOnLogin(_POSUnit);

        // [THEN] Login fails and names the ending number
        _Assert.ExpectedError('000000000010');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleThroughPOSIsBlockedBeforeThePOSEntryIsCreated()
    var
        POSEntry: Record "NPR POS Entry";
        SaleHeader: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] Ending a sale on a POS unit with the CleanCash audit handler checks the next receipt id before the POS entry is committed, so the sale is never left without a CleanCash control code

        // [GIVEN] A POS unit with the CleanCash audit handler whose number series has used 999999999998
        InitializePOS();

        // [GIVEN] A started sale with one sold item
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSMockUnit, _Salesperson, POSSale);
        POSSale.GetCurrentSale(SaleHeader);
        LibraryPOSMock.CreateItemLine(_POSSession, _Item."No.", 1);

        // [GIVEN] The number series grows past 12 characters while the sale is open
        SetLastNoUsed(_CleanCashSetup."CleanCash No. Series", '999999999999');

        // [WHEN] The sale is paid and ended
        asserterror LibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, _Item."Unit Price", '');

        // [THEN] Ending the sale fails, names the next number and no POS entry was created
        _Assert.ExpectedError('1000000000000');
        POSEntry.SetRange("Document No.", SaleHeader."Sales Ticket No.");
        _Assert.RecordIsEmpty(POSEntry);

        _POSSession.ClearAll();
        Clear(_POSSession);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure POSSessionStartIsBlockedWhenNextReceiptIdIsLongerThanTwelve()
    var
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
    begin
        // [SCENARIO] Starting the POS on a unit with the CleanCash audit handler runs the receipt id check of the POS setup safety check

        // [GIVEN] A POS unit with the CleanCash audit handler whose next receipt id still fits, so the POS starts without a setup error
        InitializePOS();
        LibraryPOSMock.InitializePOSSession(_POSSession, _POSMockUnit, _Salesperson);
        _Assert.IsFalse(_POSSession.GetErrorOnInitialize(), 'The POS session must start without a setup error while the next receipt id fits');
        _POSSession.ClearAll();
        Clear(_POSSession);

        // [GIVEN] The number series has used 999999999999
        SetLastNoUsed(_CleanCashSetup."CleanCash No. Series", '999999999999');

        // [WHEN] The POS session starts
        LibraryPOSMock.InitializePOSSession(_POSSession, _POSMockUnit, _Salesperson);

        // [THEN] The session reports a setup error
        _Assert.IsTrue(_POSSession.GetErrorOnInitialize(), 'The POS session must report a setup error when the next receipt id is longer than 12 characters');

        _POSSession.ClearAll();
        Clear(_POSSession);
    end;

    local procedure InitializePOS()
    var
        InventorySetup: Record "Inventory Setup";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        CleanCashXCCSPProtocol: Codeunit "NPR CleanCash XCCSP Protocol";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        _POSSession.ClearAll();
        Clear(_POSSession);

        if not _POSInitialized then begin
            LibraryPOSMasterData.CreatePOSSetup(POSSetup);
            LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            POSPostingProfile."POS Period Register No. Series" := '';
            POSPostingProfile.Modify();
            LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
            LibraryPOSMasterData.CreatePOSUnit(_POSMockUnit, POSStore.Code, POSPostingProfile.Code);
            LibraryPOSMasterData.CreatePOSPaymentMethod(_POSPaymentMethod, _POSPaymentMethod."Processing Type"::CASH, '', false);
            LibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, _POSMockUnit, POSStore);
            LibraryPOSMasterData.CreateSalespersonForPOSUsage(_Salesperson);
            _Item."Unit Price" := 10;
            _Item.Modify();

            if InventorySetup.Get() then begin
                InventorySetup."Automatic Cost Posting" := false;
                InventorySetup."Automatic Cost Adjustment" := InventorySetup."Automatic Cost Adjustment"::Never;
                InventorySetup.Modify();
            end;

            POSAuditProfile.Get(_POSMockUnit."POS Audit Profile");
            POSAuditProfile."Audit Handler" := CopyStr(UpperCase(CleanCashXCCSPProtocol.HandlerCode()), 1, MaxStrLen(POSAuditProfile."Audit Handler"));
            POSAuditProfile.Modify();

            _CleanCashSetup.Init();
            _CleanCashSetup.Register := _POSMockUnit."No.";
            _CleanCashSetup."Organization ID" := '5561234567';
            _CleanCashSetup."CleanCash Register No." := 'NPR-TEST-01';
            _CleanCashSetup."Show Error Message" := false;
            _CleanCashSetup."CleanCash No. Series" := CreateNoSeriesAfterLastNoUsed('999999999998');
            _CleanCashSetup.Insert();

            _POSInitialized := true;
        end;

        _CleanCashSetup.Get(_POSMockUnit."No.");
        SetLastNoUsed(_CleanCashSetup."CleanCash No. Series", '999999999998');
        Commit();
    end;

    local procedure SetLastNoUsed(NoSeriesCode: Code[20]; LastNoUsed: Code[20])
    var
        NoSeriesLine: Record "No. Series Line";
    begin
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Last No. Used" := LastNoUsed;
        NoSeriesLine.Modify();
    end;

    local procedure CreateUnusedOpenEndedNoSeries(StartingNo: Code[20]) NoSeriesCode: Code[20]
    var
        NoSeriesLine: Record "No. Series Line";
    begin
        NoSeriesCode := CreateNoSeries(StartingNo, StartingNo);
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Ending No." := '';
        NoSeriesLine."Last No. Used" := '';
        NoSeriesLine.Modify();
    end;

    local procedure CreateNoSeriesAfterLastNoUsed(LastNoUsed: Code[20]) NoSeriesCode: Code[20]
    var
        NoSeriesLine: Record "No. Series Line";
    begin
        NoSeriesCode := CreateNoSeries('000000000001', '999999999999');
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Ending No." := '';
        NoSeriesLine."Last No. Used" := LastNoUsed;
        NoSeriesLine.Modify();
    end;

    local procedure CreateNoSeriesWithSameDateContinuationLine(NextStartingNo: Code[20]; NextEndingNo: Code[20]) NoSeriesCode: Code[20]
    var
        NoSeriesLine: Record "No. Series Line";
        NextNoSeriesLine: Record "No. Series Line";
    begin
        NoSeriesCode := CreateNoSeries('000000000001', '000000000010');
        NoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NoSeriesLine.FindFirst();
        NoSeriesLine."Starting Date" := Today() - 1;
        NoSeriesLine."Last No. Used" := '000000000009';
        NoSeriesLine.Modify();

        NextNoSeriesLine := NoSeriesLine;
        NextNoSeriesLine."Line No." := NoSeriesLine."Line No." + 10000;
        NextNoSeriesLine."Starting No." := NextStartingNo;
        NextNoSeriesLine."Ending No." := NextEndingNo;
        NextNoSeriesLine."Last No. Used" := '';
        NextNoSeriesLine.Open := true;
        NextNoSeriesLine.Insert();
    end;

    local procedure CreateNoSeriesWithSameDateContinuationLineFirst(NextStartingNo: Code[20]; NextEndingNo: Code[20]) NoSeriesCode: Code[20]
    var
        NextNoSeriesLine: Record "No. Series Line";
        NoSeriesLine: Record "No. Series Line";
    begin
        // The continuation line keeps the first Line No., the line in use gets the next one, like a line entered first with the higher numbers
        NoSeriesCode := CreateNoSeries(NextStartingNo, NextEndingNo);
        NextNoSeriesLine.SetRange("Series Code", NoSeriesCode);
        NextNoSeriesLine.FindFirst();
        NextNoSeriesLine."Starting Date" := Today() - 1;
        NextNoSeriesLine."Last No. Used" := '';
        NextNoSeriesLine.Open := true;
        NextNoSeriesLine.Modify();

        NoSeriesLine := NextNoSeriesLine;
        NoSeriesLine."Line No." := NextNoSeriesLine."Line No." + 10000;
        NoSeriesLine."Starting No." := '000000000001';
        NoSeriesLine."Ending No." := '000000000010';
        NoSeriesLine."Last No. Used" := '000000000009';
        NoSeriesLine.Insert();
    end;

    local procedure AssertReceiptIdsOfMixedPOSEntry(ExpectedSalesReceiptId: Text; ExpectedReturnReceiptId: Text)
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
        POSEntry: Record "NPR POS Entry";
        SaleHeader: Record "NPR POS Sale";
        CleanCashWrapper: Codeunit "NPR CleanCash Wrapper";
        CleanCashXCCSPProtocol: Codeunit "NPR CleanCash XCCSP Protocol";
        ReturnRequestEntryNo: Integer;
        SalesRequestEntryNo: Integer;
    begin
        // The end-sale check must let the sale through, then the real No. Series must hand out the numbers the check counted on
        SaleHeader := CreatePOSSale();
        AddPOSSaleLine(SaleHeader, 1);
        AddPOSSaleLine(SaleHeader, -1);
        CleanCashWrapper.CheckReceiptIdsBeforeEndSale(SaleHeader);

        POSEntry := CreatePOSEntry();
        AddPOSEntrySalesLine(POSEntry, 1, 100);
        AddPOSEntrySalesLine(POSEntry, -1, -20);
        CleanCashXCCSPProtocol.CreateReceiptRequests(POSEntry, SalesRequestEntryNo, ReturnRequestEntryNo);

        CleanCashTransRequest.Get(SalesRequestEntryNo);
        _Assert.AreEqual(ExpectedSalesReceiptId, CleanCashTransRequest."Receipt Id", 'Receipt id of the sales request');
        CleanCashTransRequest.Get(ReturnRequestEntryNo);
        _Assert.AreEqual(ExpectedReturnReceiptId, CleanCashTransRequest."Receipt Id", 'Receipt id of the return request');
    end;

    local procedure InsertCompletedRequest(POSEntry: Record "NPR POS Entry"; RequestType: Enum "NPR CleanCash Request Type"; ReceiptId: Text[12]; ControlCode: Text[100])
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
    begin
        CleanCashTransRequest.Init();
        CleanCashTransRequest."POS Entry No." := POSEntry."Entry No.";
        CleanCashTransRequest."POS Document No." := POSEntry."Document No.";
        CleanCashTransRequest."POS Unit No." := POSEntry."POS Unit No.";
        CleanCashTransRequest."Request Type" := RequestType;
        CleanCashTransRequest."Request Send Status" := CleanCashTransRequest."Request Send Status"::COMPLETE;
        CleanCashTransRequest."Receipt Type" := CleanCashTransRequest."Receipt Type"::normal;
        CleanCashTransRequest."Receipt Id" := ReceiptId;
        CleanCashTransRequest."CleanCash Code" := ControlCode;
        CleanCashTransRequest.Insert();
    end;

    local procedure CreatePOSSale() SaleHeader: Record "NPR POS Sale"
    begin
        SaleHeader.Init();
        SaleHeader."Register No." := _POSUnit."No.";
        SaleHeader."Sales Ticket No." := NewCode();
        SaleHeader.Insert();
    end;

    local procedure AddPOSSaleLine(SaleHeader: Record "NPR POS Sale"; LineQuantity: Decimal)
    var
        SaleLine: Record "NPR POS Sale Line";
        LineNo: Integer;
    begin
        SaleLine.SetRange("Register No.", SaleHeader."Register No.");
        SaleLine.SetRange("Sales Ticket No.", SaleHeader."Sales Ticket No.");
        LineNo := SaleLine.Count() * 10000 + 10000;
        SaleLine.Init();
        SaleLine."Register No." := SaleHeader."Register No.";
        SaleLine."Sales Ticket No." := SaleHeader."Sales Ticket No.";
        SaleLine."Line No." := LineNo;
        SaleLine."Line Type" := SaleLine."Line Type"::Item;
        SaleLine.Quantity := LineQuantity;
        SaleLine."Amount Including VAT" := LineQuantity * 100;
        SaleLine.Insert();
    end;

    local procedure AddPOSSaleLineOfType(SaleHeader: Record "NPR POS Sale"; LineType: Enum "NPR POS Sale Line Type"; GenPostingType: Enum "General Posting Type"; LineQuantity: Decimal; AmountInclVAT: Decimal)
    var
        SaleLine: Record "NPR POS Sale Line";
        LineNo: Integer;
    begin
        SaleLine.SetRange("Register No.", SaleHeader."Register No.");
        SaleLine.SetRange("Sales Ticket No.", SaleHeader."Sales Ticket No.");
        LineNo := SaleLine.Count() * 10000 + 10000;
        SaleLine.Init();
        SaleLine."Register No." := SaleHeader."Register No.";
        SaleLine."Sales Ticket No." := SaleHeader."Sales Ticket No.";
        SaleLine."Line No." := LineNo;
        SaleLine."Line Type" := LineType;
        SaleLine."Gen. Posting Type" := GenPostingType;
        SaleLine.Quantity := LineQuantity;
        SaleLine."Amount Including VAT" := AmountInclVAT;
        SaleLine.Insert();
    end;

    local procedure InitializeWithOneNumberLeft()
    begin
        // A number series line 000000000001..000000000010 that has used 000000000009
        Initialize();
        _CleanCashSetup."CleanCash No. Series" := CreateNoSeries('000000000001', '000000000010');
        _CleanCashSetup.Modify();
        SetLastNoUsed(_CleanCashSetup."CleanCash No. Series", '000000000009');
    end;

    local procedure Initialize()
    begin
        _POSUnit.Init();
        _POSUnit."No." := NewCode();
        _POSUnit.Insert();

        _CleanCashSetup.Init();
        _CleanCashSetup.Register := _POSUnit."No.";
        _CleanCashSetup."Organization ID" := '5561234567';
        _CleanCashSetup."CleanCash Register No." := 'NPR-TEST-01';
        _CleanCashSetup.Insert();
    end;

    local procedure CreateNoSeries(StartingNo: Code[20]; EndingNo: Code[20]): Code[20]
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
    begin
        _LibraryUtility.CreateNoSeries(NoSeries, true, false, false);
        _LibraryUtility.CreateNoSeriesLine(NoSeriesLine, NoSeries.Code, StartingNo, EndingNo);
        exit(NoSeries.Code);
    end;

    local procedure CreatePOSEntryWithSale(AmountInclVAT: Decimal) POSEntry: Record "NPR POS Entry"
    begin
        POSEntry := CreatePOSEntry();
        AddPOSEntrySalesLine(POSEntry, 1, AmountInclVAT);
    end;

    local procedure CreatePOSEntry() POSEntry: Record "NPR POS Entry"
    begin
        POSEntry.Init();
        POSEntry."POS Unit No." := _POSUnit."No.";
        POSEntry."Document No." := NewCode();
        POSEntry."Entry Date" := Today();
        POSEntry."Document Date" := Today();
        POSEntry."Ending Time" := Time();
        POSEntry.Insert();
    end;

    local procedure AddPOSEntrySalesLine(POSEntry: Record "NPR POS Entry"; LineQuantity: Decimal; AmountInclVAT: Decimal)
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.Init();
        POSEntrySalesLine."POS Entry No." := POSEntry."Entry No.";
        POSEntrySalesLine."Line No." := POSEntrySalesLine.Count() * 10000 + 10000;
        POSEntrySalesLine."POS Unit No." := _POSUnit."No.";
        POSEntrySalesLine.Type := POSEntrySalesLine.Type::Item;
        POSEntrySalesLine.Quantity := LineQuantity;
        POSEntrySalesLine."VAT %" := 25;
        POSEntrySalesLine."Amount Incl. VAT (LCY)" := AmountInclVAT;
        POSEntrySalesLine."Amount Excl. VAT (LCY)" := AmountInclVAT / 1.25;
        POSEntrySalesLine.Insert();
    end;

    local procedure NewCode(): Code[10]
    begin
        exit(CopyStr(DelChr(Format(CreateGuid()), '=', '{}-'), 1, 10));
    end;
}
