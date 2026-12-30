codeunit 85024 "NPR Retail Voucher Tests"
{
    // [Feature] Retail Voucher Test scenarios
    Subtype = Test;

    var
        _GLSetup: Record "General Ledger Setup";
        _Item: Record "Item";
        _Item2: Record Item;
        _POSPaymentMethodCash: Record "NPR POS Payment Method";
        _POSSetup: Record "NPR POS Setup";
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _VoucherTypeDefault: Record "NPR NpRv Voucher Type";
        _VoucherTypePartial: Record "NPR NpRv Voucher Type";
        _POSSession: Codeunit "NPR POS Session";
        _Initialized: Boolean;
        _ListedVoucherNos: List of [Text];

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherInPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction - check NpRv Sales Line
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        Initialize();
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypePartial.Code, 1, 100, '', 0);
        // [THEN] Then NpRv Sales Line should exist
        NpRvSalesLine.Setrange("Register No.", SalePOS."Register No.");
        NpRvSalesLine.Setrange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        NpRvSalesLine.Setrange(Type, NpRvSalesLine.Type::"New Voucher");
        NpRvSalesLine.Setrange("Voucher Type", _VoucherTypePartial.Code);
        Assert.Istrue(NpRvSalesLine.FindFirst(), 'NpRv Sales Line exists with matching info issued voucher');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherFinishPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash - check Retail Voucher exist with correct amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypePartial.Code, 1, VoucherAmount, '', 0);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount, '');
        // [THEN] Retail Voucher should Exist with correct amount
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypePartial.Code);
        Assert.Istrue(NpRvVoucher.FindFirst(), 'Issued Voucher exists ');
        NpRvVoucher.Calcfields("Amount");
        Assert.AreEqual(VoucherAmount, NpRvVoucher."Amount", 'Issued Voucher Initial Amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueMultiplePartialVouchersFinishPOSTransaction()
    // [SCENARIO] Issue Multiple Vouchers In POS Transaction pay with cash - check Retail Voucher exist with correct count
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        VoucherAmount: Decimal;
        VoucherCount: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        VoucherCount := LibraryRandom.RandInt(50);
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypePartial.Code, VoucherCount, VoucherAmount, '', 0);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount * VoucherCount, '');
        // [THEN] Retail Voucher should Exist with correct amount
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypePartial.Code);
        Assert.AreEqual(VoucherCount, NpRvVoucher.Count(), 'Count of issued vouchers not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithReferenceNumberAndAmount()
    // [SCENARIO] Issue Voucher with amount and reference number
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
        Assert: Codeunit "Assert";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        VoucherAmount: Decimal;
        ReferenceNo: Text[50];
    begin
        Initialize();
        // [GIVEN] Voucher Amount and Reference number
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        ReferenceNo := GetRandomVoucherReferenceNo();

        // [WHEN] Issue voucher
        NpRvVoucherMgt.IssueVoucher(_VoucherTypeDefault.Code, ReferenceNo, VoucherAmount);

        // [THEN] Voucher and Voucher Entry should Exist with correct amount
        NpRvVoucher.SetRange("Reference No.", ReferenceNo);
        Assert.IsTrue(NpRvVoucher.FindFirst(), 'Voucher exists.');

        NpRvVoucherEntry.SetRange("Entry Type", NpRvVoucherEntry."Entry Type"::"Issue Voucher");
        NpRvVoucherEntry.SetRange("Voucher No.", NpRvVoucher."No.");

        Assert.IsTrue(NpRvVoucherEntry.FindFirst(), 'Voucher Entry exists.');
        Assert.AreEqual(VoucherAmount, NpRvVoucherEntry.Amount, 'Voucher Amount not according to test scenario');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVouchersWithQuantityNumberAndAmount()
    // [SCENARIO] Issue Vouchers with quantity and amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
        Assert: Codeunit "Assert";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        VoucherAmount: Decimal;
        Quantity: Integer;
        CountBefore: Integer;
    begin
        Initialize();
        // [GIVEN] Voucher Amount and Quantity
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        Quantity := GetRandomInteger(100);

        CountBefore := NpRvVoucher.Count();

        // [WHEN] Issue vouchers
        NpRvVoucherMgt.IssueVouchers(_VoucherTypeDefault.Code, Quantity, VoucherAmount);

        // [THEN] Voucher and Voucher Entry should Exist with correct amount
        Assert.AreEqual(CountBefore + Quantity, NpRvVoucher.Count(), 'Voucher Count not according to test scenario');

        NpRvVoucher.SetRange("Voucher Type", _VoucherTypeDefault.Code);
        NpRvVoucher.FindLast();
        NpRvVoucherEntry.SetRange("Entry Type", NpRvVoucherEntry."Entry Type"::"Issue Voucher");
        NpRvVoucherEntry.SetRange("Voucher No.", NpRvVoucher."No.");

        Assert.IsTrue(NpRvVoucherEntry.FindFirst(), 'Voucher Entry exists.');
        Assert.AreEqual(VoucherAmount, NpRvVoucherEntry.Amount, 'Voucher Amount not according to test scenario');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherScanVoucherFull()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction use whole voucher amount
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherScanVoucherPartial()
    // [SCENARIO] Issue Voucher - partially use voucher end transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction, don't use whole voucher amount
        CreateItemTransaction(VoucherAmount - 1);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction ended, Archived Retail Voucher Exist and Retail Voucher  is open
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvVoucher.CalcFields(Open);
        Assert.AreEqual(true, NpRvVoucher.Open, 'Voucher open not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherScanVoucherIn2TransactionsEnd()
    // [SCENARIO] Issue Voucher - fully use voucher end 2 transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount - LibraryRandom.RandDecInRange(1, Round(VoucherAmount, 1) - 1, LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        NpRvVoucher.CalcFields(Amount);
        CreateItemTransaction(NpRvVoucher.Amount);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherScanVoucherIn2TransactionsDontEnd()
    // [SCENARIO] Issue Voucher - fully use voucher , don't end 2. transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transactions
        CreateItemTransaction(VoucherAmount - LibraryRandom.RandDecInRange(1, Round(VoucherAmount, 1), LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        NpRvVoucher.CalcFields(Amount);
        CreateItemTransaction(NpRvVoucher.Amount + LibraryRandom.RandDec(10000, LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction didn't end, Archived Retail Voucher Exist and Retail Voucher Exist (because transaction didn't end)
        Assert.AreEqual(false, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(true, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherScanVoucherIn2TransactionsDontEndPayWithCash()
    // [SCENARIO] Issue Voucher - fully use voucher , don't end 2. transaction with voucher but with cash
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        VoucherAmount: Decimal;
        Suggestion: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount - LibraryRandom.RandDecInRange(0, Round(VoucherAmount - 1, 1), LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        NpRvVoucher.CalcFields(Amount);
        CreateItemTransaction(NpRvVoucher.Amount + LibraryRandom.RandDecInRange(0, Round(VoucherAmount - 1, 1), LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction didn't end
        Assert.AreEqual(false, TransactionEnded, 'Second Transaction end with voucher not according to test scenario.');
        _POSSession.GetPaymentLine(POSPaymentLine);
        Suggestion := POSPaymentLine.CalculateRemainingPaymentSuggestionInCurrentSale(_POSPaymentMethodCash);
        // Pay the rest
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, Suggestion, '');
        // [THEN] Check if Transaction ended, Archived Retail Voucher Exist and Retail Voucher don't exist
        Assert.AreEqual(true, TransactionEnded, 'Second Transaction end with cash not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherTryScanArhivedVoucher()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
        VourcherRedeemedErr: Label 'The voucher with Reference No. %1 has already been redeemed in another transaction on %2.', Comment = '%1 - voucher reference number, 2% - date';
        Text005: Label 'Invalid Reference No. %1';
        ArchVoucher: Record "NPR NpRv Arch. Voucher";
        ArchvoucherEntry: Record "NPR NpRv Arch. Voucher Entry";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        Assert: Codeunit "Assert";
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        CreateItemTransaction(NpRvVoucher.Amount);
        // [THEN] Check if error when reusing voucher
        asserterror NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        if NpRvVoucherMgt.FindArchivedVoucher(NpRvVoucher."Voucher Type", NpRvVoucher."Reference No.", ArchVoucher) then begin
            ArchvoucherEntry.SetCurrentKey("Arch. Voucher No.");
            ArchvoucherEntry.SetRange("Arch. Voucher No.", ArchVoucher."No.");
            if ArchvoucherEntry.FindLast() then
                Assert.ExpectedError(StrSubstNo(VourcherRedeemedErr, NpRvVoucher."Reference No.", ArchvoucherEntry."Posting Date"))
            else
                Assert.ExpectedError(StrSubstNo(Text005, NpRvVoucher."Reference No."));
        end
        else
            Assert.ExpectedError(StrSubstNo(Text005, NpRvVoucher."Reference No."));
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherPayWithVoucherFull()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction use whole voucher amount
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherPayWithVoucherPartial()
    // [SCENARIO] Issue Voucher - partially use voucher end transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction, don't use whole voucher amount
        CreateItemTransaction(VoucherAmount - 1);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction ended, Archived Retail Voucher Exist and Retail Voucher  is open
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvVoucher.CalcFields(Open);
        Assert.AreEqual(true, NpRvVoucher.Open, 'Voucher open not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherPayWithVoucherIn2TransactionsEnd()
    // [SCENARIO] Issue Voucher - fully use voucher end 2 transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount - LibraryRandom.RandDecInRange(1, Round(VoucherAmount, 1) - 1, LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        NpRvVoucher.CalcFields(Amount);
        CreateItemTransaction(NpRvVoucher.Amount);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherPayWithVoucherIn2TransactionsDontEnd()
    // [SCENARIO] Issue Voucher - fully use voucher , don't end 2. transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transactions
        CreateItemTransaction(VoucherAmount - LibraryRandom.RandDecInRange(1, Round(VoucherAmount, 1), LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        NpRvVoucher.CalcFields(Amount);
        CreateItemTransaction(NpRvVoucher.Amount + LibraryRandom.RandDec(10000, LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction didn't end, Archived Retail Voucher Exist and Retail Voucher Exist (because transaction didn't end)
        Assert.AreEqual(false, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(true, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherPayWithVoucherIn2TransactionsDontEndPayWithCash()
    // [SCENARIO] Issue Voucher - fully use voucher , don't end 2. transaction with voucher but with cash
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        VoucherAmount: Decimal;
        Suggestion: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transactions
        CreateItemTransaction(VoucherAmount - LibraryRandom.RandDecInRange(0, Round(VoucherAmount - 1, 1), LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        NpRvVoucher.CalcFields(Amount);
        CreateItemTransaction(NpRvVoucher.Amount + LibraryRandom.RandDecInRange(0, Round(VoucherAmount - 1, 1), LibraryRandom.RandIntInRange(0, 2)));
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction didn't end
        Assert.AreEqual(false, TransactionEnded, 'Second Transaction end with voucher not according to test scenario.');
        _POSSession.GetPaymentLine(POSPaymentLine);
        Suggestion := POSPaymentLine.CalculateRemainingPaymentSuggestionInCurrentSale(_POSPaymentMethodCash);
        //Pay the rest with cash
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, Suggestion, '');
        // [THEN] Check if Transaction ended, Archived Retail Voucher Exist and Retail Voucher don't exist
        Assert.AreEqual(true, TransactionEnded, 'Second Transaction end with cash not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherTryPayWithArhivedVoucher()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        CreateItemTransaction(NpRvVoucher.Amount);
        TransactionEnded := false;
        // [THEN] Check if error when reusing voucher
        asserterror TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        Assert.IsFalse(TransactionEnded, 'Transaction should not end');
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherDiscountAmtFinishPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash - check Retail Voucher exist with correct amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        DiscountAmt: Decimal;
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        DiscountAmt := LibraryRandom.RandDecInRange(0, Round(VoucherAmount, 1), LibraryRandom.RandIntInRange(0, 2));
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypePartial.Code, 1, VoucherAmount, '0', DiscountAmt);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount - DiscountAmt, '');
        // [THEN] Retail Voucher Exist
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypePartial.Code);
        Assert.Istrue(NpRvVoucher.FindFirst(), 'Issued Voucher exists.');
        NpRvVoucher.Calcfields("Amount");
        Assert.AreEqual(VoucherAmount, NpRvVoucher."Amount", 'Issued Voucher Initial Amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssuePartialVoucherDiscountPctFinishPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash - check Retail Voucher exist with correct amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        DiscountPct: Decimal;
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        DiscountPct := LibraryRandom.RandDecInRange(0, 100, LibraryRandom.RandIntInRange(0, 2));
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypePartial.Code, 1, VoucherAmount, '1', DiscountPct);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, Round(VoucherAmount - VoucherAmount * DiscountPct / 100, _POSPaymentMethodCash."Rounding Precision"), '');
        // [THEN] Retail Voucher Exist
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypePartial.Code);
        Assert.Istrue(NpRvVoucher.FindFirst(), 'Issued Voucher exists ');
        NpRvVoucher.Calcfields("Amount");
        Assert.AreEqual(VoucherAmount, NpRvVoucher."Amount", 'Issued Voucher Initial Amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherInPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction - check NpRv Sales Line
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        Initialize();
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypeDefault.Code, 1, 100, '', 0);
        // [THEN] Then NpRv Sales Line should exist
        NpRvSalesLine.Setrange("Register No.", SalePOS."Register No.");
        NpRvSalesLine.Setrange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        NpRvSalesLine.Setrange(Type, NpRvSalesLine.Type::"New Voucher");
        NpRvSalesLine.Setrange("Voucher Type", _VoucherTypeDefault.Code);
        Assert.Istrue(NpRvSalesLine.FindFirst(), 'NpRv Sales Line exists with matching info issued voucher');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherFinishPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash - check Retail Voucher exist with correct amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypeDefault.Code, 1, VoucherAmount, '', 0);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount, '');
        // [THEN] Retail Voucher should Exist with correct amount
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypeDefault.Code);
        Assert.Istrue(NpRvVoucher.FindFirst(), 'Issued Voucher exists ');
        NpRvVoucher.Calcfields("Amount");
        Assert.AreEqual(VoucherAmount, NpRvVoucher."Amount", 'Issued Voucher Initial Amount not according to test scenario.');
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherScanVoucherFull()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //Create new transaction use whole voucher amount
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault.Code, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherScanVoucherPartial()
    // [SCENARIO] Issue Voucher - partially use voucher end transaction
    var
        SalePOS: Record "NPR POS Sale";
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //Create new transaction, don't use whole voucher amount
        CreateItemTransaction(VoucherAmount - 1);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault.Code, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction ended, Archived Retail Voucher Exist and Voucher for remaining amount is issued
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.", NpRvVoucher."Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        NpRvVoucher.Reset();
        NpRvVoucher.SetRange("Issue Document No.", SalePOS."Sales Ticket No.");
        Assert.AreEqual(true, NpRvVoucher.FindFirst(), 'Issued Voucher open not according to test scenario.');
        NpRvVoucher.CalcFields(Open, Amount);
        Assert.AreEqual(1, NpRvVoucher.Amount, 'Issued Voucher Amount not according to test scenario.');

    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherTryScanArhivedVoucher()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault.Code, NpRvVoucher."Reference No.");
        CreateItemTransaction(NpRvVoucher.Amount);
        TransactionEnded := false;
        // [THEN] Check if error when reusing voucher
        asserterror TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault.Code, NpRvVoucher."Reference No.");
        Assert.IsFalse(TransactionEnded, 'Transaction should not end');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherPayWithVoucherFull()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //Create new transaction use whole voucher amount
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherPayWithVoucherPartial()
    // [SCENARIO] Issue Voucher - partially use voucher end transaction
    var
        SalePOS: Record "NPR POS Sale";
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        TransactionEnded: Boolean;
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //Create new transaction, don't use whole voucher amount
        CreateItemTransaction(VoucherAmount - 1);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        // [THEN] Check if Transaction ended, Archived Retail Voucher Exist and Retail Voucher  is open        
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.", NpRvVoucher."Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        NpRvVoucher.Reset();
        NpRvVoucher.SetRange("Issue Document No.", SalePOS."Sales Ticket No.");
        Assert.AreEqual(true, NpRvVoucher.FindFirst(), 'Issued Voucher open not according to test scenario.');
        NpRvVoucher.CalcFields(Open, Amount);
        Assert.AreEqual(1, NpRvVoucher.Amount, 'Issued Voucher Amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherTryPayWithArhivedVoucher()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        TransactionEnded: Boolean;
        VoucherAmount: Decimal;
        VoucherNotValidErr: Label 'Voucher %1 is not valid.';
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //Create new transaction
        CreateItemTransaction(VoucherAmount);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        CreateItemTransaction(NpRvVoucher.Amount);
        // [THEN] Check if error when reusing voucher
        asserterror TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _VoucherTypeDefault."Payment Type", VoucherAmount, NpRvVoucher."Reference No.");
        Assert.ExpectedError(StrSubstNo(VoucherNotValidErr, NpRvVoucher."Reference No."));
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherDiscountAmtFinishPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash - check Retail Voucher exist with correct amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        DiscountAmt: Decimal;
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        DiscountAmt := LibraryRandom.RandDecInRange(0, Round(VoucherAmount, 1), LibraryRandom.RandIntInRange(0, 2));
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypeDefault.Code, 1, VoucherAmount, '0', DiscountAmt);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount - DiscountAmt, '');
        // [THEN] Retail Voucher Exist
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypeDefault.Code);
        Assert.Istrue(NpRvVoucher.FindFirst(), 'Issued Voucher exists.');
        NpRvVoucher.Calcfields("Amount");
        Assert.AreEqual(VoucherAmount, NpRvVoucher."Amount", 'Issued Voucher Initial Amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueDefaultVoucherDiscountPctFinishPOSTransaction()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash - check Retail Voucher exist with correct amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        LibraryRandom: Codeunit "Library - Random";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        DiscountPct: Decimal;
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        DiscountPct := LibraryRandom.RandDecInRange(0, 100, LibraryRandom.RandIntInRange(0, 2));
        // [GIVEN] POS Transaction
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypeDefault.Code, 1, VoucherAmount, '1', DiscountPct);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, Round(VoucherAmount - VoucherAmount * DiscountPct / 100, _POSPaymentMethodCash."Rounding Precision"), '');
        // [THEN] Retail Voucher Exist
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", _VoucherTypeDefault.Code);
        Assert.Istrue(NpRvVoucher.FindFirst(), 'Issued Voucher exists ');
        NpRvVoucher.Calcfields("Amount");
        Assert.AreEqual(VoucherAmount, NpRvVoucher."Amount", 'Issued Voucher Initial Amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TopUpPartialVoucher()
    // [SCENARIO] Issue Voucher In POS Transaction pay with cash -  use voucher for item transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        TransactionEnded: Boolean;
        VoucherAmount: Decimal;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction use whole voucher amount
        NpRvVoucherMgt.TopUpVoucher(_POSSession, NpRvVoucher."No.", '', VoucherAmount, 0, 0);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount, '');
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvVoucher.CalcFields(Amount);
        Assert.AreEqual(VoucherAmount * 2, NpRvVoucher.Amount, 'Voucher amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TestMaxVoucherCountPerVoucherType()
    // [SCENARIO] Issue Voucher In POS Transaction, set Max Voucher Count on Voucher Type and exceed it
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        MaxCountErr: Label '%1 for %2 %3 is exceeded.';
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // Create voucher should not fail
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //set Max Qty on Voucher Type to all vouchers + 2
        SetMaxVoucherCountOnVoucherType(_VoucherTypePartial);
        // Create voucher should not fail - 1
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        // Create voucher should not fail - 2
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        // Create voucher should  fail
        asserterror CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        Assert.ExpectedError(StrSubstNo(MaxCountErr, _VoucherTypePartial.FieldCaption("Max Voucher Count"), _VoucherTypePartial.TableCaption, _VoucherTypePartial.Code));
        SetMaxVoucherCountOnVoucherType(_VoucherTypePartial, 0); //cleanup
    end;


    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TestAmountPerVoucherType()
    // [SCENARIO] Set fixed amount on Voucher Type, create Voucher with random amount and created Voucher should have fixed amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        FixedVoucherAmount, RandomVoucherAmount : Decimal;
    begin
        exit; //TODO: [Test result: FAIL] Fixing in progress
        Initialize();
        FixedVoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        RandomVoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        //set Voucher Amount on Voucher Type 
        SetVoucherAmountVoucherType(FixedVoucherAmount);

        // Create voucher with any amount
        CreateVoucherInPOSTransaction(NpRvVoucher, RandomVoucherAmount, FixedVoucherAmount, _VoucherTypePartial.Code);
        NpRvVoucher.CalcFields("Initial Amount");
        Assert.AreEqual(_VoucherTypePartial."Voucher Amount", NpRvVoucher."Initial Amount", 'Issued Voucher Initial Amount not according to test scenario.');
        SetVoucherAmountVoucherType(0); //cleanup
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TestDatesPerVoucherType()
    // [SCENARIO] Set fixed amount on Voucher Type, create Voucher with random amount and created Voucher should have fixed amount
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        StartingDateTime, EndingDateTime : DateTime;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // Date different than today
        StartingDateTime := CreateDateTime(20210101D, Time());
        EndingDateTime := CreateDateTime(20250101D, Time());
        // set Dates on Voucher Type 
        SetDatesToVoucherType(StartingDateTime, EndingDateTime);
        // Create voucher with any amount
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        // Check
        Assert.AreEqual(_VoucherTypePartial."Starting Date", NpRvVoucher."Starting Date", 'Issued Voucher Starting Date not according to test scenario.');
        Assert.AreEqual(_VoucherTypePartial."Ending Date", NpRvVoucher."Ending Date", 'Issued Voucher Ending Date not according to test scenario.');
        SetDatesToVoucherType(0DT, 0DT); //cleanup
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TestStoreGroupPerVoucherType()
    // [SCENARIO] Set Store Group on Voucher Type, try to use voucher in wrong company
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
        NotAllowedErr: Label '%1 %2 is not allowed to be used in store %3', Comment = '%1 = Voucher Type Caption, %2 = Voucher Type Code, %3 = Store Code';
    begin
        Initialize();
        SetStoreGroupPerVoucherType(CreateStoreGroup());
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        // [GIVEN] Voucher created in POS Transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        //Create new transaction use whole voucher amount
        CreateItemTransaction(VoucherAmount);
        //Usage of the voucher should fail 
        asserterror TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        Assert.ExpectedError(StrSubstNo(NotAllowedErr, _VoucherTypePartial.TableCaption(), _VoucherTypePartial.Code, _POSStore.Code));
        //Usage of the voucher should succeed after adding store to store group 
        CreateStoreGroupLine(_VoucherTypePartial."POS Store Group", _POSStore.Code);
        TransactionEnded := NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN] Check ifTransaction ended, Archived Retail Voucher Exist and Retail Voucher doesn't Exist
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
        NpRvArchVoucher.SetRange("Reference No.");
        Assert.Istrue(NpRvArchVoucher.FindFirst(), 'Archived Voucher exists ');
        Assert.AreEqual(false, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
        SetStoreGroupPerVoucherType('');//cleanup
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TestDisabledOnWeb()
    // [SCENARIO] Create voucher, disable it for web, API function should return error
    var
        Voucher, NpRvVoucher : Record "NPR NpRv Voucher";
        ExtVoucherWS: codeunit "NPR NpRv Ext. Voucher WS";
        Assert: Codeunit "Assert";
        Found: Boolean;
    begin
        Initialize();

        // Create voucher with any amount
        CreateVoucherInPOSTransaction(NpRvVoucher, 100, _VoucherTypePartial.Code);
        // Check
        Found := ExtVoucherWS.FindVoucher(_VoucherTypePartial.Code, NpRvVoucher."Reference No.", Voucher);
        Assert.AreEqual(true, Found, 'Find Voucher before disabling for web not according to test scenario.');
        NpRvVoucher."Disabled for Web Service" := true;
        NpRvVoucher.Modify();
        Found := ExtVoucherWS.FindVoucher(_VoucherTypePartial.Code, NpRvVoucher."Reference No.", Voucher);
        Assert.AreEqual(false, Found, 'Find Voucher before disabling for web not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherOnForeignCurrencySalesOrder()
    // [SCENARIO] Issue a retail voucher on a sales order with foreign currency - verify amount is stored in LCY
    var
        Currency: Record Currency;
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        SalesHeader: Record "Sales Header";
        Assert: Codeunit "Assert";
        CurrencyExchangeRate: Decimal;
        VoucherAmountFCY: Decimal;
        VoucherAmountLCY: Decimal;
        VoucherNo: Code[20];
    begin
        // [GIVEN] A sales order in foreign currency with exchange rate 0.13
        Initialize();
        CurrencyExchangeRate := 0.13;
        CreateCurrencyWithExchangeRate(Currency, CurrencyExchangeRate);
        VoucherAmountFCY := 100;
        VoucherAmountLCY := Round(VoucherAmountFCY / CurrencyExchangeRate, Currency."Amount Rounding Precision"); // 769.23 in LCY

        // [WHEN] Issue a voucher worth 100 FCY on the sales order and post it
        VoucherNo := CreateAndPostSalesOrderWithNewVoucher(SalesHeader, Currency.Code, VoucherAmountFCY, _VoucherTypePartial.Code);

        // [THEN] Voucher amount should be stored in LCY on both voucher and voucher entry
        NpRvVoucher.Get(VoucherNo);
        NpRvVoucher.CalcFields(Amount);
        Assert.AreNearlyEqual(VoucherAmountLCY, NpRvVoucher.Amount, 0.01, 'Voucher amount should be converted to LCY');

        NpRvVoucherEntry.SetRange("Voucher No.", NpRvVoucher."No.");
        NpRvVoucherEntry.FindFirst();
        Assert.AreNearlyEqual(VoucherAmountLCY, NpRvVoucherEntry.Amount, 0.01, 'Voucher entry amount should be in LCY');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemPartialVoucherOnForeignCurrencySalesOrder()
    // [SCENARIO] Partially redeem a retail voucher on a sales order with foreign currency
    var
        Currency: Record Currency;
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        SalesHeader: Record "Sales Header";
        Assert: Codeunit "Assert";
        CurrencyExchangeRate: Decimal;
        OrderAmountFCY: Decimal;
        RedemptionAmountLCY: Decimal;
        VoucherAmountLCY: Decimal;
    begin
        // [GIVEN] A voucher with 1000 LCY available
        Initialize();
        VoucherAmountLCY := 1000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmountLCY, _VoucherTypePartial.Code);

        // [GIVEN] A sales order in foreign currency with exchange rate 0.13
        CurrencyExchangeRate := 0.13;
        CreateCurrencyWithExchangeRate(Currency, CurrencyExchangeRate);
        OrderAmountFCY := 100;
        RedemptionAmountLCY := Round(OrderAmountFCY / CurrencyExchangeRate, Currency."Amount Rounding Precision"); // 769.23 in LCY

        // [WHEN] Use the voucher to pay 100 on the FCY sales order and post it
        CreateAndPostSalesOrderWithVoucherRedemption(SalesHeader, NpRvVoucher, Currency.Code, OrderAmountFCY);

        // [THEN] Voucher should have correct LCY remaining amount
        NpRvVoucher.Find();
        NpRvVoucher.CalcFields(Amount);
        Assert.AreNearlyEqual(VoucherAmountLCY - RedemptionAmountLCY, NpRvVoucher.Amount, 0.01, StrSubstNo('Remaining voucher amount should be %1 LCY after redemption', VoucherAmountLCY - RedemptionAmountLCY));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemFullVoucherOnForeignCurrencySalesOrderWithRounding1()
    // [SCENARIO] Fully redeem a retail voucher on a sales order in a foreign currency, where the remaining amount on the voucher is slightly bigger than the order amount due to a rounding difference
    var
        Currency: Record Currency;
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        SalesHeader: Record "Sales Header";
        Assert: Codeunit "Assert";
        CurrencyExchangeRate: Decimal;
        OrderAmountFCY: Decimal;
        VoucherAmountLCY: Decimal;
    begin
        // [GIVEN] A voucher with 500 LCY available
        Initialize();
        VoucherAmountLCY := 500;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmountLCY, _VoucherTypePartial.Code);

        // [GIVEN] A sales order in foreign currency with exchange rate 0.132345
        CurrencyExchangeRate := 0.132345;
        CreateCurrencyWithExchangeRate(Currency, CurrencyExchangeRate);
        OrderAmountFCY := Round(VoucherAmountLCY * CurrencyExchangeRate, Currency."Amount Rounding Precision"); // 500 LCY, which equals 66.17 FCY

        // [WHEN] Use the voucher to pay the full amount and post.
        // The voucher redemption amount will be 498.98 LCY when calculated from 66.17 FCY. So, there will be a rounding difference of 0.02 LCY, but the voucher should still be redeemed in full and archived.
        CreateAndPostSalesOrderWithVoucherRedemption(SalesHeader, NpRvVoucher, Currency.Code, OrderAmountFCY);

        // [THEN] Voucher should be archived
        Assert.IsFalse(NpRvVoucher.Find(), 'Voucher should no longer exist after full redemption');
        NpRvArchVoucher.SetRange("Reference No.", NpRvVoucher."Reference No.");
        Assert.IsTrue(NpRvArchVoucher.FindFirst(), 'Archived voucher should exist');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemFullVoucherOnForeignCurrencySalesOrderWithRounding2()
    // [SCENARIO] Fully redeem a retail voucher on a sales order in a foreign currency, where the remaining amount on the voucher is slightly less than the order amount due to a rounding difference
    var
        Currency: Record Currency;
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        SalesHeader: Record "Sales Header";
        Assert: Codeunit "Assert";
        CurrencyExchangeRate: Decimal;
        OrderAmountFCY: Decimal;
        VoucherAmountLCY: Decimal;
    begin
        // [GIVEN] A voucher with 200 LCY available
        Initialize();
        VoucherAmountLCY := 200;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmountLCY, _VoucherTypePartial.Code);

        // [GIVEN] A sales order in foreign currency with exchange rate 0.132345
        CurrencyExchangeRate := 0.132345;
        CreateCurrencyWithExchangeRate(Currency, CurrencyExchangeRate);
        OrderAmountFCY := Round(VoucherAmountLCY * CurrencyExchangeRate, Currency."Amount Rounding Precision"); // 200 LCY, which equals 26.47 FCY

        // [WHEN] Use the voucher to pay the full amount and post.
        // The voucher redemption amount will be 200.01 LCY when calculated from 26.47 FCY. So, there will be a rounding difference of 0.01 LCY, but the voucher should still be redeemed in full and archived.
        CreateAndPostSalesOrderWithVoucherRedemption(SalesHeader, NpRvVoucher, Currency.Code, OrderAmountFCY);

        // [THEN] Voucher should be archived
        Assert.IsFalse(NpRvVoucher.Find(), 'Voucher should no longer exist after full redemption');
        NpRvArchVoucher.SetRange("Reference No.", NpRvVoucher."Reference No.");
        Assert.IsTrue(NpRvArchVoucher.FindFirst(), 'Archived voucher should exist');
    end;

#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemFullVoucherOnEcommerceForeignCurrencySalesOrderWithRounding()
    // [SCENARIO] Fully redeem a retail voucher as payment on an ecommerce sales order in a
    // foreign currency. The redemption must be recorded in LCY on the voucher entries (retail vouchers
    // are an LCY instrument), and the voucher fully redeemed despite the FCY→LCY rounding difference.
    var
        Currency: Record Currency;
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NpRvArchVoucherEntry: Record "NPR NpRv Arch. Voucher Entry";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        Assert: Codeunit "Assert";
        CurrencyExchangeRate: Decimal;
        OrderAmountFCY: Decimal;
        VoucherAmountLCY: Decimal;
    begin
        // [GIVEN] A voucher with 200 LCY available
        Initialize();
        VoucherAmountLCY := 200;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmountLCY, _VoucherTypePartial.Code);

        // [GIVEN] A foreign currency with exchange rate 0.132345
        CurrencyExchangeRate := 0.132345;
        CreateCurrencyWithExchangeRate(Currency, CurrencyExchangeRate);
        OrderAmountFCY := Round(VoucherAmountLCY * CurrencyExchangeRate, Currency."Amount Rounding Precision"); // 26.47 FCY (= 200.01 LCY when converted back)

        // [WHEN] The voucher pays the FCY ecommerce order in full and the resulting sales order is posted
        CreateAndProcessEcommerceSalesOrderWithVoucherRedemption(NpRvVoucher, Currency.Code, OrderAmountFCY, VoucherAmountLCY);

        // [THEN] The voucher is fully redeemed and archived (0.01 LCY rounding difference is absorbed)
        Assert.IsFalse(NpRvVoucher.Find(), 'Voucher should no longer exist after full redemption');
        Assert.IsTrue(NpRvVoucherMgt.FindArchivedVoucher(NpRvVoucher."Voucher Type", NpRvVoucher."Reference No.", NpRvArchVoucher), 'Archived voucher should exist after full redemption');

        // [THEN] The redemption entry is stored in LCY (approx. -200), never the FCY payment amount (-26.47)
        NpRvArchVoucherEntry.SetCurrentKey("Arch. Voucher No.");
        NpRvArchVoucherEntry.SetRange("Arch. Voucher No.", NpRvArchVoucher."No.");
        NpRvArchVoucherEntry.SetRange("Entry Type", NpRvArchVoucherEntry."Entry Type"::Payment);
        Assert.IsTrue(NpRvArchVoucherEntry.FindLast(), 'Redemption (Payment) entry should exist on the archived voucher');
        Assert.AreNearlyEqual(-VoucherAmountLCY, NpRvArchVoucherEntry.Amount, 0.02, 'Redemption entry amount must be in LCY (approx. -200), not the FCY payment amount (-26.47)');
    end;
#endif

    procedure Initialize()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        //Clean any previous mock session
        _POSSession.ClearAll();
        Clear(_POSSession);

        if not _Initialized then begin
            if not _GLSetup.Get() then begin
                _GLSetup.Init();
                _GLSetup.Insert();
            end;
            if _GLSetup."LCY Code" = '' then
                _GLSetup."LCY Code" := 'LCY';
            _GLSetup."Amount Rounding Precision" := 0.01;
            _GLSetup."Unit-Amount Rounding Precision" := 0.00001;
            _GLSetup.Modify();

            NPRLibraryPOSMasterData.CreatePartialVoucherType(_VoucherTypePartial, false);
            NPRLibraryPOSMasterData.CreateDefaultVoucherType(_VoucherTypeDefault, false);
            NPRLibraryPOSMasterData.CreateReturnVoucherType(_VoucherTypePartial.Code, _VoucherTypeDefault.Code);
            NPRLibraryPOSMasterData.CreatePOSSetup(_POSSetup);
            NPRLibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            NPRLibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, _POSUnit, _POSStore);
            NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item2, _POSUnit, _POSStore);
            NPRLibraryPOSMasterData.CreatePOSPaymentMethod(_POSPaymentMethodCash, _POSPaymentMethodCash."Processing Type"::CASH, '', false);
            _POSPaymentMethodCash."Rounding Precision" := 0.01;
            _POSPaymentMethodCash.Modify();

            _Initialized := true;
        end;

        NPRLibraryPOSMasterData.ItemReferenceCleanup();
        DeleteVoucherItemsDefaultVoucher(_VoucherTypeDefault."Payment Type");

        Commit();
    end;

    local procedure CreateVoucherInPOSTransaction(var NpRvVoucher: Record "NPR NpRv Voucher"; VoucherAmount: Decimal; VoucherTypeCode: Code[20])
    var
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, VoucherTypeCode, 1, VoucherAmount, '', 0);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount, '');
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();

        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", VoucherTypeCode);
        NpRvVoucher.FindFirst();
    end;

    local procedure CreateVoucherInPOSTransaction(var NpRvVoucher: Record "NPR NpRv Voucher"; VoucherAmount: Decimal; PaymentAmount: Decimal; VoucherTypeCode: Code[20])
    var
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        // [WHEN] Create line with issue voucher, finish transaction
        NPRLibraryPOSMock.CreateVoucherLine(_POSSession, VoucherTypeCode, 1, VoucherAmount, '', 0);
        NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, PaymentAmount, '');
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();

        NpRvVoucher.Setrange("Issue Register No.", SalePOS."Register No.");
        NpRvVoucher.SetRange("Issue Document Type", NpRvVoucher."Issue Document Type"::"Audit Roll");
        NpRvVoucher.Setrange("Issue Document No.", POSEntry."Document No.");
        NpRvVoucher.Setrange("Voucher Type", VoucherTypeCode);
        NpRvVoucher.FindFirst();
    end;


    local procedure CreateItemTransaction(VoucherAmount: Decimal)
    var
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
    begin
        _Item.Get(_Item."No.");
        _Item."Unit Price" := VoucherAmount;
        _Item.Modify();
        NPRLibraryPOSMock.CreateItemLine(_POSSession, _Item."No.", 1);
        NPRLibraryPOSMasterData.OpenPOSUnit(_POSUnit);
    end;

    local procedure CreateTwoItemTransaction(FirstItemUnitPrice: Decimal; SecondItemUnitPrice: Decimal)
    var
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
    begin
        _Item.Get(_Item."No.");
        _Item."Unit Price" := FirstItemUnitPrice;
        _Item.Modify();
        _Item2.Get(_Item2."No.");
        _Item2."Unit Price" := SecondItemUnitPrice;
        _Item2.Modify();
        NPRLibraryPOSMock.CreateItemLine(_POSSession, _Item."No.", 1);
        NPRLibraryPOSMock.CreateItemLine(_POSSession, _Item2."No.", 1);
        NPRLibraryPOSMasterData.OpenPOSUnit(_POSUnit);
    end;

    internal procedure GetRandomVoucherAmount(PaymentMethod: Code[20]): Decimal
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        LibraryRandom: Codeunit "Library - Random";
    begin
        LibraryRandom.Init();
        POSPaymentMethod.Get(PaymentMethod);
        //Avoid lower limit to be zero for those cases where discount amount is greater then zero
        exit(Round(LibraryRandom.RandDecInRange(100, 10000, LibraryRandom.RandIntInRange(0, 2)), POSPaymentMethod."Rounding Precision"));
    end;

    local procedure GetRandomVoucherReferenceNo(): Text[50]
    var
        LibraryRandom: Codeunit "Library - Random";
    begin
        LibraryRandom.Init();
        exit(LibraryRandom.RandText(50));
    end;

    local procedure GetRandomInteger(Range: Integer): Integer
    var
        LibraryRandom: Codeunit "Library - Random";
    begin
        LibraryRandom.Init();
        exit(LibraryRandom.RandInt(Range));
    end;

    local procedure SetMaxVoucherCountOnVoucherType(_VoucherTypePartial: Record "NPR NpRv Voucher Type")
    begin
        _VoucherTypePartial.Get(_VoucherTypePartial.Code);
        _VoucherTypePartial.CalcFields("Voucher Qty. (Closed)", "Voucher Qty. (Open)", "Arch. Voucher Qty.");
        _VoucherTypePartial."Max Voucher Count" := _VoucherTypePartial."Voucher Qty. (Closed)" + _VoucherTypePartial."Voucher Qty. (Open)" + _VoucherTypePartial."Arch. Voucher Qty." + 2;
        _VoucherTypePartial.Modify();
    end;

    local procedure SetMaxVoucherCountOnVoucherType(_VoucherTypePartial: Record "NPR NpRv Voucher Type"; MaxCount: Integer)
    begin
        _VoucherTypePartial.Get(_VoucherTypePartial.Code);
        _VoucherTypePartial."Max Voucher Count" := MaxCount;
        _VoucherTypePartial.Modify();
    end;

    local procedure SetVoucherAmountVoucherType(VoucherAmount: Decimal)
    begin
        _VoucherTypePartial.Get(_VoucherTypePartial.Code);
        _VoucherTypePartial."Voucher Amount" := VoucherAmount;
        _VoucherTypePartial.Modify();
    end;

    local procedure SetDatesToVoucherType(StartingDateTime: DateTime; EndingDateTime: DateTime)
    begin
        _VoucherTypePartial.Get(_VoucherTypePartial.Code);
        _VoucherTypePartial."Starting Date" := StartingDateTime;
        _VoucherTypePartial."Ending Date" := EndingDateTime;
        _VoucherTypePartial.Modify();
    end;

    local procedure SetStoreGroupPerVoucherType(StoreGroup: Code[20])
    begin
        _VoucherTypePartial.Get(_VoucherTypePartial.Code);
        _VoucherTypePartial."POS Store Group" := StoreGroup;
        _VoucherTypePartial.Modify();
    end;

    local procedure CreateStoreGroup(): Code[20]
    var
        POSStoreGroup: Record "NPR POS Store Group";
    begin
        if not POSStoreGroup.Get('TEST') then begin
            POSStoreGroup.Init();
            POSStoreGroup."No." := 'TEST';
            POSStoreGroup.Insert();
        end;
        exit(POSStoreGroup."No.");
    end;

    local procedure CreateStoreGroupLine(POSStoreGroup: Code[20]; POSStoreCode: Code[10])
    var
        POSStoreGroupLine: Record "NPR POS Store Group Line";
    begin
        POSStoreGroupLine.Init();
        POSStoreGroupLine."No." := POSStoreGroup;
        POSStoreGroupLine."POS Store" := POSStoreCode;
        POSStoreGroupLine.Insert();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]

    [HandlerFunctions('OpenVoucherCardHandler')]
    procedure CheckExistingVoucher()
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSActionCheckVoucherB: codeunit "NPR POS Action:Check Voucher B";
        VoucherAmount: Decimal;
    begin
        // [SCENARIO] Scanned Reference No. open Voucher Card Page
        // [GIVEN] Voucher created in POS Transaction
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        // [WHEN]
        POSActionCheckVoucherB.CheckVoucher(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.");
        // [THEN] Voucher Card opens. Caught by OpenVoucherCardHandler 
    end;

    [ModalPageHandler]
    procedure OpenVoucherCardHandler(var VoucherCard: Page "NPR NpRv Voucher Card"; var ActionResponse: Action)
    begin
        ActionResponse := Action::Cancel;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CheckMissingVoucher()
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        POSActionCheckVoucherB: codeunit "NPR POS Action:Check Voucher B";
        VoucherAmount: Decimal;
        ReferenceNo: Text[50];
        NotFoundErr: Label 'Reference No. %1 and Voucher Type %2 not found', Comment = '%1=Voucher Reference No;%2=Voucher Type Code';
    begin
        // [SCENARIO] Scanned Reference No. caused error
        // [GIVEN] Voucher created in POS Transaction
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypePartial."Payment Type");
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        //[WHEN]
        ReferenceNo := NpRvVoucher."Reference No.";
        NpRvVoucher.Delete(); //Voucher doesn't exist anymore
        // [THEN] 
        asserterror POSActionCheckVoucherB.CheckVoucher(_VoucherTypeDefault.Code, ReferenceNo);
        Assert.ExpectedError(StrSubstNo(NotFoundErr, ReferenceNo, _VoucherTypeDefault.Code));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VoucherListHandler')]
    procedure ScanVoucherListShowsOnlyOpenVouchersOfButtonType()
    var
        ClosedVoucher: Record "NPR NpRv Voucher";
        OpenVoucher: Record "NPR NpRv Voucher";
        OtherTypeVoucher: Record "NPR NpRv Voucher";
        SelectedVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        // [SCENARIO] The voucher list of a scan voucher button with a voucher type shows only the open vouchers of that type
        // [GIVEN] A used up voucher of the button's type that stays in the voucher table because it allows top-up
        Initialize();
        CreateVoucherInPOSTransaction(ClosedVoucher, 100, _VoucherTypePartial.Code);
        ClosedVoucher."Allow Top-up" := true;
        ClosedVoucher.Modify();
        CreateItemTransaction(100);
        NPRLibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, ClosedVoucher."Reference No.");
        ClosedVoucher.Find();
        ClosedVoucher.CalcFields(Open);
        ClosedVoucher.TestField(Open, false);
        // [GIVEN] An open voucher of the button's type and an open voucher of another type
        CreateVoucherInPOSTransaction(OpenVoucher, 100, _VoucherTypePartial.Code);
        CreateVoucherInPOSTransaction(OtherTypeVoucher, 100, _VoucherTypeDefault.Code);
        // [WHEN] The cashier leaves the reference number blank and the voucher list opens
        NpRvVoucherMgt.GetVoucher('', _VoucherTypePartial.Code, true, SelectedVoucher);
        // [THEN] The list shows the open voucher of the button's type and neither of the other two
        Assert.IsTrue(_ListedVoucherNos.Contains(OpenVoucher."No."), 'The open voucher of the button''s type is missing in the list.');
        Assert.IsFalse(_ListedVoucherNos.Contains(OtherTypeVoucher."No."), 'The list shows a voucher of another type.');
        Assert.IsFalse(_ListedVoucherNos.Contains(ClosedVoucher."No."), 'The list shows a closed voucher.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VoucherListHandler')]
    procedure ScanVoucherListWithoutTypeShowsAllTypes()
    var
        DefaultVoucher: Record "NPR NpRv Voucher";
        PartialVoucher: Record "NPR NpRv Voucher";
        SelectedVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        // [SCENARIO] The voucher list of a scan voucher button without a voucher type shows the open vouchers of every type
        // [GIVEN] Open vouchers of two types
        Initialize();
        CreateVoucherInPOSTransaction(PartialVoucher, 100, _VoucherTypePartial.Code);
        CreateVoucherInPOSTransaction(DefaultVoucher, 100, _VoucherTypeDefault.Code);
        // [WHEN] The cashier leaves the reference number blank and the voucher list opens
        NpRvVoucherMgt.GetVoucher('', '', true, SelectedVoucher);
        // [THEN] The list shows both vouchers
        Assert.IsTrue(_ListedVoucherNos.Contains(PartialVoucher."No."), 'The voucher of the partial type is missing in the list.');
        Assert.IsTrue(_ListedVoucherNos.Contains(DefaultVoucher."No."), 'The voucher of the default type is missing in the list.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VoucherListHandler')]
    procedure ScanVoucherListReadsTypeCodeAsCodeNotAsFilter()
    var
        OtherTypeVoucher: Record "NPR NpRv Voucher";
        OwnVoucher: Record "NPR NpRv Voucher";
        SelectedVoucher: Record "NPR NpRv Voucher";
        StarVoucherType: Record "NPR NpRv Voucher Type";
        Assert: Codeunit "Assert";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        // [SCENARIO] The voucher list of a scan voucher button shows only the button's voucher type when the type's code works as a filter for another type too
        // [GIVEN] A voucher type with the code of the partial type plus a *
        Initialize();
        StarVoucherType := _VoucherTypePartial;
        StarVoucherType.Code := CopyStr(_VoucherTypePartial.Code + '*', 1, MaxStrLen(StarVoucherType.Code));
        StarVoucherType.Insert();
        // [GIVEN] An open voucher of each of the two types
        CreateVoucherInPOSTransaction(OwnVoucher, 100, StarVoucherType.Code);
        CreateVoucherInPOSTransaction(OtherTypeVoucher, 100, _VoucherTypePartial.Code);
        // [WHEN] The cashier leaves the reference number blank and the voucher list opens
        NpRvVoucherMgt.GetVoucher('', StarVoucherType.Code, true, SelectedVoucher);
        // [THEN] The list shows only the voucher of the button's type
        Assert.IsTrue(_ListedVoucherNos.Contains(OwnVoucher."No."), 'The voucher of the button''s type is missing in the list.');
        Assert.IsFalse(_ListedVoucherNos.Contains(OtherTypeVoucher."No."), 'The list shows a voucher of another type.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VoucherListHandler')]
    procedure ClosingEmptyScanVoucherListGivesNoError()
    var
        UnusedVoucherType: Record "NPR NpRv Voucher Type";
        Assert: Codeunit "Assert";
        Context: Codeunit "NPR POS JSON Helper";
        FrontEnd: Codeunit "NPR POS Front End Management";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSActionScanVoucher2: Codeunit "NPR POS Action Scan Voucher2";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
        Parameters: JsonObject;
        Root: JsonObject;
    begin
        // [SCENARIO] Closing the voucher list of a scan voucher button gives no error when the button's voucher type has no vouchers
        // [GIVEN] A voucher type without vouchers
        Initialize();
        UnusedVoucherType := _VoucherTypePartial;
        UnusedVoucherType.Code := 'UNUSED';
        UnusedVoucherType.Insert();
        // [GIVEN] A sale to pay
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        CreateItemTransaction(100);
        Commit();
        // [WHEN] The cashier leaves the reference number blank and closes the voucher list
        Parameters.Add('EnableVoucherList', true);
        Root.Add('parameters', Parameters);
        Root.Add('VoucherRefNo', '');
        Root.Add('voucherType', UnusedVoucherType.Code);
        Context.InitializeJObjectParser(Root);
        _POSSession.GetFrontEnd(FrontEnd, true);
        FrontEnd.SetWorkflowID(1);
        _POSSession.GetSaleLine(POSSaleLine);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSetup(POSSetup);
        POSActionScanVoucher2.RunWorkflow('calculateVoucherInformation', Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);
        // [THEN] The list was empty and no error came up
        Assert.AreEqual(0, _ListedVoucherNos.Count(), 'The list shows a voucher although the voucher type has none.');
    end;

    [ModalPageHandler]
    procedure VoucherListHandler(var Vouchers: TestPage "NPR NpRv Vouchers")
    begin
        Clear(_ListedVoucherNos);
        if Vouchers.First() then
            repeat
                _ListedVoucherNos.Add(Vouchers."No.".Value());
            until not Vouchers.Next();
        Vouchers.Cancel().Invoke();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TopupExtendsVoucher()
    // [SCENARIO] Test if topup extends voucher
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        Assert: Codeunit "Assert";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        TransactionEnded: Boolean;
        VoucherAmount: Decimal;
        ReferenceNo: Text[50];
        DFormula: DateFormula;
        NewEndingDT: DateTime;
    begin
        Initialize();

        // [GIVEN] Voucher Amount and Reference number
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        ReferenceNo := GetRandomVoucherReferenceNo();

        // [WHEN] Issue voucher
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        _VoucherTypePartial."Top-up Extends Ending Date" := true;
        Evaluate(DFormula, '<11Y>'); //any big valid period
        _VoucherTypePartial."Valid Period" := DFormula;
        _VoucherTypePartial.Modify();

        //Topup voucher
        NpRvVoucherMgt.TopUpVoucher(_POSSession, NpRvVoucher."No.", '', VoucherAmount, 0, 0);
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, VoucherAmount, '');
        // [THEN] Check if new ending date is created
        NpRvVoucher.Get(NpRvVoucher."No.");
        NewEndingDT := CreateDateTime(CalcDate(_VoucherTypePartial."Valid Period", DT2Date(CurrentDateTime())), DT2Time(CurrentDateTime()));
        Assert.AreNearlyEqual(0, NewEndingDT - NpRvVoucher."Ending Date", 2000, 'Voucher Ending Date not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    internal procedure SetReferenceNoOnSaleLineThatIsNotVoucher()
    var
        Item: Record Item;
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        POSActionSetVoucherRefNo: Codeunit "NPR POS Action Set Vch Ref NoB";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        Assert: Codeunit Assert;
        POSSaleLine: Codeunit "NPR POS Sale Line";
        ReferenceNo: Text[50];
        LineTypeErrorLbl: Label 'The line is not a voucher. Please select a voucher.';
    begin
        // [SCENARIO] Set reference number on sale line that is not of type voucher
        // - Add sale line that is not a voucher(item i.e.)
        // - Try setting reference no on that sale line
        // - Check if reference no is not applied and error is thrown

        Initialize();

        // [GIVEN] POS Transaction
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        //[GIVEN] Random reference number
        ReferenceNo := GetRandomVoucherReferenceNo();

        // [GIVEN] Item in the POS Sale
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);

        LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        //[WHEN]
        asserterror POSActionSetVoucherRefNo.AssignReferenceNo(SaleLinePOS, '', ReferenceNo);
        // [THEN] Reference number cannot be applied on sale line which is not voucher
        Assert.ExpectedError(LineTypeErrorLbl);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    internal procedure SetEmptyReferenceNoOnVoucher()
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        POSActionSetVoucherRefNo: Codeunit "NPR POS Action Set Vch Ref NoB";
        Assert: Codeunit Assert;
        POSSaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        EmptyReferenceNoErrorLbl: Label 'Reference No. cannot be empty.';
    begin
        // [SCENARIO] Set empty reference number on voucher 
        // - Add sale line of type voucher
        // - Try setting empty reference no on voucher
        // - Check if reference no is not applied and error is thrown

        Initialize();

        // [GIVEN] POS Transaction and default voucher created
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        LibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypeDefault.Code, 1, VoucherAmount, '', 0);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        //[WHEN] Apply empty reference number
        asserterror POSActionSetVoucherRefNo.AssignReferenceNo(SaleLinePOS, '', '');
        // [THEN] Reference number cannot be empty
        Assert.ExpectedError(EmptyReferenceNoErrorLbl);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    internal procedure ChangeVoucherReferenceNoWhichIsAlreadySet()
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvSalesLineRef: Record "NPR NpRv Sales Line Ref.";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        POSActionSetVoucherRefNo: Codeunit "NPR POS Action Set Vch Ref NoB";
        Assert: Codeunit Assert;
        POSSaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        ReferenceNo: Text[50];
    begin
        // [SCENARIO] Change reference no of voucher with different one
        // - Add sale line of type voucher
        // - Try setting reference no on voucher that already has one
        // - Check if reference no is applied

        Initialize();

        // [GIVEN] POS Transaction and default voucher created
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");
        LibraryPOSMock.CreateVoucherLine(_POSSession, _VoucherTypeDefault.Code, 1, VoucherAmount, '', 0);

        //[GIVEN] Random reference number
        ReferenceNo := GetRandomVoucherReferenceNo();

        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        //[WHEN]
        POSActionSetVoucherRefNo.AssignReferenceNo(SaleLinePOS, '', ReferenceNo);

        NpRvSalesLine.Reset();
        NpRvSalesLine.SetRange("Retail ID", SaleLinePOS.SystemId);
        if not NpRvSalesLine.FindFirst() then
            Error(GetLastErrorText());

        NpRvSalesLineRef.Reset();
        NpRvSalesLineRef.SetCurrentKey("Sales Line Id");
        NpRvSalesLineRef.Setrange("Sales Line Id", NpRvSalesLine.Id);
        if not NpRvSalesLineRef.FindFirst() then
            Error(GetLastErrorText());

        // [THEN] Reference is applied on voucher
        Assert.AreEqual(NpRvSalesLineRef."Reference No.", ReferenceNo, 'Reference No. not applied according to scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatNoDiscountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, no discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatNoDiscountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatNoDiscountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatNoDiscountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, no discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatNoDiscountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatNoDiscountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountPctNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountPctCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountPctCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountPctNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountPctCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountPctCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountAmountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountAmountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountAmountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountAmountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountAmountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountAmountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatNoDiscountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, no discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatNoDiscountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatNoDiscountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatNoDiscountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, no discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatNoDiscountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatNoDiscountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountPctNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountPctCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountPctCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountPctNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountPctCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountPctCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountAmountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountAmountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountAmountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountAmountNoCustomerPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountAmountCustomerWithoutVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountAmountCustomerWithVATPricesNoVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices without VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := false;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatNoDiscountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, no discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatNoDiscountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatNoDiscountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatNoDiscountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, no discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatNoDiscountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatNoDiscountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, no discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountPctNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountPctCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountPctCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountPctNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountPctCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountPctCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountAmountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountAmountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherNoVatDiscountAmountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountAmountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountAmountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyNoVatDiscountAmountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. No VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] VAT change on voucher - 0% VAT
        ChangeGLAccountNoVAT(_VoucherTypeDefault."Account No.");

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatNoDiscountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, no discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatNoDiscountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatNoDiscountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatNoDiscountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, no discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatNoDiscountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatNoDiscountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, no discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, 0, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountPctNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountPctCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountPctCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountPctNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountPctCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountPctCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := GetRandomVoucherAmount(_VoucherTypeDefault."Payment Type");

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '1', Qty, VoucherAmount, 50, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", VoucherAmount * Qty * SaleLinePOS."Discount %" / 100, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountAmountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountAmountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherWithVatDiscountAmountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 1;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountAmountNoCustomerPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, no customer, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountAmountCustomerWithoutVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer without VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        POSSaleTaxCalc: Codeunit "NPR POS Sale Tax Calc.";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        VoucherAmountExclVAT: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := false;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        VoucherAmountExclVAT := POSSaleTaxCalc.CalcAmountWithoutVAT(VoucherAmount, SaleLinePOS."VAT %", _GLSetup."Amount Rounding Precision");

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmountExclVAT, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucherTwoQtyWithVatDiscountAmountCustomerWithVATPricesWithVAT()
    // [SCENARIO] Check voucher price and amount including VAT when issue voucher on POS that has POS view profile prices with VAT. 
    //            Check voucher amount after posting. With VAT, discount, customer with VAT, two quantity on transaction
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSViewProfile: Record "NPR POS View Profile";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Customer: Record Customer;
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSIssueMgt: Codeunit "NPR NpRv Issue POSAction Mgt-B";
        LibrarySales: Codeunit "Library - Sales";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        VoucherAmount: Decimal;
        DiscountAmount: Decimal;
        Qty: Integer;
    begin
        Initialize();
        VoucherAmount := 2000;

        // [GIVEN] POS view profile and POS transaction
        LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
        POSViewProfile."Show Prices Including VAT" := true;
        POSViewProfile.Modify(true);
        LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(_POSUnit, POSViewProfile.Code);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Sale with customer attached
        LibrarySales.CreateCustomer(Customer);
        Customer."Prices Including VAT" := true;
        Customer.Modify(true);
        POSSale.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        // [WHEN] Create line with issue voucher
        Qty := 2;
        _POSSession.GetSaleLine(POSSaleLine);
        DiscountAmount := 500;
        POSIssueMgt.IssueVoucherCreate(POSSaleLine, NpRvVoucher, _VoucherTypeDefault, '0', Qty, VoucherAmount, DiscountAmount, '');
        POSIssueMgt.CreateNpRvSalesLine(POSSale, NpRvSalesLine, NpRvVoucher, _VoucherTypeDefault, POSSaleLine);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        // [THEN] Check if voucher price and amount including VAT is calculated correctly
        Assert.AreNearlyEqual(SaleLinePOS."Unit Price", VoucherAmount, 0.1, 'Issued voucher price not calculated correctly.');
        Assert.AreNearlyEqual(SaleLinePOS."Amount Including VAT", (VoucherAmount - DiscountAmount) * Qty, 0.1, 'Issued voucher amount including VAT not calculated correctly.');

        EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS, VoucherAmount, Qty);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemVoucherWithReservations()
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        PaymentLinePOS: Record "NPR POS Sale Line";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSale: Codeunit "NPR POS Sale";
        Assert: Codeunit "Assert";
        SalePOS: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        ItemTransactionAmount: Decimal;
        VoucherAmount: Decimal;
        ReservationAmount: Decimal;
    begin
        if not NpRvVoucherMgt.VoucherReservationByAmountFeatureEnabled() then
            exit;
        //[Scenario] Pay with Voucher Reserved on other transactions
        Initialize();
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        // [GIVEN]
        POSSale.GetCurrentSale(SalePOS);
        ItemTransactionAmount := 200;
        VoucherAmount := 100;
        ReservationAmount := 10;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        // [WHEN]

        CreateReservationLine(_VoucherTypePartial, NpRvVoucher, ReservationAmount, '1234', NpRvSalesLine);
        CreateItemTransaction(ItemTransactionAmount);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        LibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        // [THEN]
        _POSSession.GetPaymentLine(POSPaymentLine);
        POSPaymentLine.GetCurrentPaymentLine(PaymentLinePOS);

        Assert.AreEqual(PaymentLinePOS."Amount Including VAT", VoucherAmount - ReservationAmount, 'Voucher Payment Amount not according to test scenario, it should be 90');
        //
    end;

    procedure IssueReturnVoucherForItemPresentOnPOSSale()
    // [SCENARIO] Add an item on POS sale for return. Issure return voucher and end transaction. Check if transaction ended correctly
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        TransactionEnded: Boolean;
    begin
        Initialize();

        // [GIVEN] Initialize POS session and sale
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Create and return item in POS transaction
        CreateItemTransaction(2000);
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetLast();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        SaleLinePOS.Validate(Quantity, -1);
        SaleLinePOS.Modify();

        // [WHEN] Issue return voucher
        NpRvVoucherMgt.IssueReturnVoucher(_POSSession, _VoucherTypeDefault.Code, -SaleLinePOS."Amount Including VAT", '', '', false, false, false);

        // [THEN] Check if sale ended correctly
        TransactionEnded := LibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, 0, '');
        Assert.IsTrue(TransactionEnded, 'Transaction end is not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemNotAddedToVoucherItemsOnPOSSale()
    // [SCENARIO] Add an item to sale which is not added to payment method linked to voucher. Scan the voucher. Check if voucher can be used with item
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentMethodOut: Record "NPR POS Payment Method";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSActionScanVoucher2B: Codeunit "NPR POS Action Scan Voucher2B";
        RemainingAmount: Decimal;
        VoucherHasItemLimitation: Boolean;
    begin
        Initialize();

        //Add random item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", '1000');

        // [GIVEN] Initialize POS session and sale
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);

        // [GIVEN] Voucher created in POS transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, 500, _VoucherTypeDefault.Code);

        // [GIVEN] Create item in new POS transaction
        CreateItemTransaction(2000);

        // [THEN] Simulate the behavior of scanning the voucher
        _POSSession.GetPaymentLine(POSPaymentLine);
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, RemainingAmount);
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);

        // [THEN] Check if voucher scanned correctly
        Assert.IsTrue(VoucherHasItemLimitation and (RemainingAmount = 0), 'Voucher can be used with item on POS sale and that is not according to scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemVoucherWithReservationsVoucherNotArchived()
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: record "NPR NpRv Arch. Voucher";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSale: Codeunit "NPR POS Sale";
        Assert: Codeunit "Assert";
        SalePOS: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        ItemTransactionAmount: Decimal;
        VoucherAmount: Decimal;
        ReservationAmount: Decimal;
        TransactionEnded: boolean;
    begin
        if not NpRvVoucherMgt.VoucherReservationByAmountFeatureEnabled() then
            exit;
        //[Scenario] Pay with Voucher with reservation, voucher should not be archived on sale end.
        Initialize();
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        // [GIVEN]
        POSSale.GetCurrentSale(SalePOS);
        ItemTransactionAmount := 50;
        VoucherAmount := 100;
        ReservationAmount := 30;

        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        CreateReservationLine(_VoucherTypePartial, NpRvVoucher, ReservationAmount, '1234', NpRvSalesLine);
        // [WHEN]
        CreateItemTransaction(ItemTransactionAmount);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        // [THEN]
        TransactionEnded := LibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');

        NpRvArchVoucher.SetRange("Reference No.", NpRvVoucher."Reference No.");
        Assert.IsFalse(NpRvArchVoucher.FindFirst(), 'Voucher should not be archived.');
        Assert.AreEqual(true, NpRvVoucher.Get(NpRvVoucher."No."), 'Voucher record not according to test scenario.');
    end;

#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReserveAmountLargerthanVoucherAmount()
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        RetailVoucherAgent: Codeunit "NPR RetailVoucherAgent";
        POSSale: Codeunit "NPR POS Sale";
        Assert: Codeunit "Assert";
        SalePOS: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Response: Codeunit "NPR API Response";
        VoucherAmount: Decimal;
        ReservationSuccessful: boolean;
        JsonText: Text;
        JsonObject: JsonObject;
        JsonToken: JsonToken;
    begin
        //[Scenario] Reserve Amount Larger than Voucher Amount
        Initialize();
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        // [GIVEN]
        POSSale.GetCurrentSale(SalePOS);
        VoucherAmount := 100;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);

        // [WHEN]
        JsonText := '{"documentNo": "12345", "amount": 150.0 }';
        if JsonObject.ReadFrom(JsonText) then
            JsonToken := JsonObject.AsToken();

        // [THEN]
        ReservationSuccessful := RetailVoucherAgent.DoRequest(NpRvVoucher, JsonToken, Response, true);
        Assert.AreEqual(false, ReservationSuccessful, 'Reservation should not have been successful');
    end;
#endif

#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReserveVoucherWithDifferentAmounts()
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        RetailVoucherAgent: Codeunit "NPR RetailVoucherAgent";
        POSSale: Codeunit "NPR POS Sale";
        Assert: Codeunit "Assert";
        SalePOS: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Response: Codeunit "NPR API Response";
        VoucherAmount: Decimal;
        ReservationSuccessful: boolean;
        JsonText: Text;
        JsonObject: JsonObject;
        JsonToken: JsonToken;
    begin
        if not NpRvVoucherMgt.VoucherReservationByAmountFeatureEnabled() then
            exit;
        //[Scenario] Double Reservation on voucher amount.
        Initialize();
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        // [GIVEN]
        POSSale.GetCurrentSale(SalePOS);
        VoucherAmount := 100;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);

        // [WHEN]
        JsonText := '{"documentNo": "12345", "amount": 75.0 }';
        if JsonObject.ReadFrom(JsonText) then
            JsonToken := JsonObject.AsToken();

        // [THEN]
        ReservationSuccessful := RetailVoucherAgent.DoRequest(NpRvVoucher, JsonToken, Response, true);
        Assert.AreEqual(true, ReservationSuccessful, 'Reservation should have been successful');

        CreateReservationLine(_VoucherTypePartial, NpRvVoucher, 75, '1234', NpRvSalesLine);

        JsonText := '{"documentNo": "123456", "amount": 75.0 }';
        if JsonObject.ReadFrom(JsonText) then
            JsonToken := JsonObject.AsToken();

        ReservationSuccessful := RetailVoucherAgent.DoRequest(NpRvVoucher, JsonToken, Response, true);
        Assert.AreEqual(false, ReservationSuccessful, 'Reservation should not have been successful');

    end;
#endif

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RedeemVoucherWithCancelReservations()
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSale: Codeunit "NPR POS Sale";
        Assert: Codeunit "Assert";
        SalePOS: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        ItemTransactionAmount: Decimal;
        VoucherAmount: Decimal;
        ReservationAmount: Decimal;
        TransactionEnded: boolean;
    begin
        if not NpRvVoucherMgt.VoucherReservationByAmountFeatureEnabled() then
            exit;
        //[Scenario] Pay with Voucher with cancelled reservation
        Initialize();
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        // [GIVEN]
        POSSale.GetCurrentSale(SalePOS);
        ItemTransactionAmount := 100;
        VoucherAmount := 100;
        ReservationAmount := 60;

        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypePartial.Code);
        CreateReservationLine(_VoucherTypePartial, NpRvVoucher, ReservationAmount, '1234', NpRvSalesLine);
        // [WHEN]
        CreateItemTransaction(ItemTransactionAmount);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        // [THEN]
        TransactionEnded := LibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        Assert.AreEqual(false, TransactionEnded, 'Transaction end not according to test scenario.');

        //Cancel Reservation
        NpRvSalesLine.Delete(true);
        TransactionEnded := LibraryPOSMock.PayWithVoucherAndTryEndSaleAndStartNew(_POSSession, _VoucherTypePartial.Code, NpRvVoucher."Reference No.");
        Assert.AreEqual(true, TransactionEnded, 'Transaction end not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashoutVoucher()
    // [SCENARIO] Create voucher. Check if successfully cashed out.
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        CashoutVoucherB: Codeunit "NPR Cashout Voucher B";
        ReferenceNo: Text[50];
        VoucherAmount: Decimal;
        TransactionEnded: Boolean;
    begin
        Initialize();

        // [GIVEN] Voucher created in POS Transaction
        VoucherAmount := 1000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        ReferenceNo := NpRvVoucher."Reference No.";

        //Create new transaction and cashout voucher
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        CashoutVoucherB.ApplyVoucherPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", POSSale, POSPaymentLine, POSSaleLine);

        // [THEN] End sale and check if voucher successfuly cashed out
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, 0, '');
        Assert.IsTrue(TransactionEnded, 'Transaction end not according to test scenario.');
        Clear(NpRvVoucher);
        NpRvVoucher.SetRange("Reference No.", ReferenceNo);
        asserterror NpRvVoucher.FindFirst();
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        if POSEntry.FindFirst() then;
        POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntryPaymentLine.SetRange("POS Payment Method Code", _POSPaymentMethodCash.Code);
        if POSEntryPaymentLine.FindFirst() then;
        Assert.AreEqual(POSEntryPaymentLine.Amount, -VoucherAmount, 'Voucher amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashoutVoucherWithCommissionPercentage()
    // [SCENARIO] Create voucher. Check if successfully cashed out with % commission.
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        CashoutVoucherB: Codeunit "NPR Cashout Voucher B";
        ReferenceNo: Text[50];
        VoucherAmount: Decimal;
        Commision: Decimal;
        CommisionAmount: Decimal;
        TransactionEnded: Boolean;
        InsertCommissionSuccess: Boolean;
        CommisionType: Option Percentage,Amount;
    begin
        Initialize();

        // [GIVEN] Voucher created in POS Transaction
        VoucherAmount := 1000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        ReferenceNo := NpRvVoucher."Reference No.";

        //Create new transaction and cashout voucher with % commission
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        CashoutVoucherB.ApplyVoucherPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", POSSale, POSPaymentLine, POSSaleLine);
        Commision := 10;
        InsertCommissionSuccess := CashoutVoucherB.InsertCommision(_VoucherTypeDefault."Account No.", _VoucherTypeDefault.Code, CommisionType::Percentage, Commision, POSPaymentLine, POSSaleLine);
        Assert.IsTrue(InsertCommissionSuccess, 'Commission % insert not according to scenario.');

        // [THEN] End sale and check if voucher successfuly cashed out
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, 0, '');
        Assert.IsTrue(TransactionEnded, 'Transaction end not according to test scenario.');
        Clear(NpRvVoucher);
        NpRvVoucher.SetRange("Reference No.", ReferenceNo);
        asserterror NpRvVoucher.FindFirst();
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        if POSEntry.FindFirst() then;
        POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntryPaymentLine.SetRange("POS Payment Method Code", _POSPaymentMethodCash.Code);
        if POSEntryPaymentLine.FindFirst() then;
        CommisionAmount := VoucherAmount * Commision / 100;
        // [THEN] Check if commission applied correctly
        Assert.AreEqual(POSEntryPaymentLine.Amount, -VoucherAmount + CommisionAmount, 'Voucher amount not according to test scenario.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CashoutVoucherWithCommissionAmount()
    // [SCENARIO] Create voucher. Check if successfully cashed out with amount commission.
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit "Assert";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        CashoutVoucherB: Codeunit "NPR Cashout Voucher B";
        ReferenceNo: Text[50];
        VoucherAmount: Decimal;
        CommisionAmount: Decimal;
        TransactionEnded: Boolean;
        InsertCommissionSuccess: Boolean;
        CommisionType: Option Percentage,Amount;
    begin
        Initialize();

        // [GIVEN] Voucher created in POS Transaction
        VoucherAmount := 1000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);
        ReferenceNo := NpRvVoucher."Reference No.";

        //Create new transaction and cashout voucher with amount commission
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);
        CashoutVoucherB.ApplyVoucherPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", POSSale, POSPaymentLine, POSSaleLine);
        CommisionAmount := 200;
        InsertCommissionSuccess := CashoutVoucherB.InsertCommision(_VoucherTypeDefault."Account No.", _VoucherTypeDefault.Code, CommisionType::Amount, CommisionAmount, POSPaymentLine, POSSaleLine);
        Assert.IsTrue(InsertCommissionSuccess, 'Commission % insert not according to scenario.');

        // [THEN] End sale and check if voucher successfuly cashed out
        TransactionEnded := NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, 0, '');
        Assert.IsTrue(TransactionEnded, 'Transaction end not according to test scenario.');
        Clear(NpRvVoucher);
        NpRvVoucher.SetRange("Reference No.", ReferenceNo);
        asserterror NpRvVoucher.FindFirst();
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        if POSEntry.FindFirst() then;
        POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntryPaymentLine.SetRange("POS Payment Method Code", _POSPaymentMethodCash.Code);
        if POSEntryPaymentLine.FindFirst() then;
        // [THEN] Check if commission applied correctly
        Assert.AreEqual(POSEntryPaymentLine.Amount, -VoucherAmount + CommisionAmount, 'Voucher amount not according to test scenario.');
    end;

    local procedure CreateReservationLine(NpRvVoucherType: Record "NPR NpRv Voucher Type"; NpRvVoucher: Record "NPR NpRv Voucher"; Amount: Decimal; DocumentNo: Text[50]; var NpRvSalesLine: Record "NPR NpRv Sales Line")
    begin
        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
        NpRvSalesLine."External Document No." := DocumentNo;
        NpRvSalesLine.Type := NpRvSalesLine.Type::Payment;
        NpRvSalesLine."Voucher Type" := NpRvVoucherType.Code;
        NpRvSalesLine."Voucher No." := NpRvVoucher."No.";
        NpRvSalesLine."Reference No." := NpRvVoucher."Reference No.";
        NpRvSalesLine.Description := NpRvVoucher.Description;
        NpRvSalesLine.Amount := Amount;
        NpRvSalesLine.Insert();
    end;

    procedure ScanVoucherWithItemAddedToVoucherItemsOnPOSSale()
    // [SCENARIO] Add an item to POS sale which is added to payment method linked to voucher. Scan the voucher with amount lesser than one on POS sale. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentMethodOut: Record "NPR POS Payment Method";
        PaymentSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        POSActionScanVoucher2B: Codeunit "NPR POS Action Scan Voucher2B";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Sale: Codeunit "NPR POS Sale";
        SaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        SuggestedAmount: Decimal;
        VoucherHasItemLimitation: Boolean;
        ActionContext: JsonObject;
    begin
        Initialize();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 500;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [GIVEN] Create item in new POS transaction
        CreateItemTransaction(2000);

        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);

        // [THEN] Scan the voucher
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, SuggestedAmount);
        if SuggestedAmount > VoucherAmount then
            SuggestedAmount := VoucherAmount;
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);
        Assert.IsTrue(VoucherHasItemLimitation and (SuggestedAmount <> 0), 'Voucher cannot be used with item on POS sale and that is not according to scenario.');
        POSActionScanVoucher2B.ProcessPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", SuggestedAmount, Sale, POSPaymentLine, SaleLine, false, ActionContext);

        PaymentSaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        PaymentSaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        PaymentSaleLinePOS.SetRange(Date, SalePOS.Date);
        PaymentSaleLinePOS.SetRange("Line Type", PaymentSaleLinePOS."Line Type"::"POS Payment");
        PaymentSaleLinePOS.SetRange("No.", POSPaymentMethodOut.Code);
        PaymentSaleLinePOS.SetRange("Discount Code", NpRvVoucher."No.");
        PaymentSaleLinePOS.FindFirst();

        // [THEN] Check if amount on POS payment sale line is calculated correctly
        Assert.IsTrue(PaymentSaleLinePOS."Amount Including VAT" = VoucherAmount, 'Voucher not applied correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemAddedToVoucherItemsOnPOSSaleOverpayWithVoucher()
    // [SCENARIO] Add an item to POS sale which is added to payment method linked to voucher. Scan the voucher with amount higher than one on POS sale. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentMethodOut: Record "NPR POS Payment Method";
        PaymentSaleLinePOS: Record "NPR POS Sale Line";
        ReturnVoucherPaymentSaleLinePOS: Record "NPR POS Sale Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        POSActionScanVoucher2B: Codeunit "NPR POS Action Scan Voucher2B";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Sale: Codeunit "NPR POS Sale";
        SaleLine: Codeunit "NPR POS Sale Line";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        SuggestedAmount: Decimal;
        VoucherHasItemLimitation: Boolean;
        ActionContext: JsonObject;
    begin
        Initialize();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [GIVEN] Create item in new POS transaction
        CreateItemTransaction(500);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetLast();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);

        // [THEN] Scan the voucher
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, SuggestedAmount);
        if SuggestedAmount > VoucherAmount then
            SuggestedAmount := VoucherAmount;
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);
        Assert.IsTrue(VoucherHasItemLimitation and (SuggestedAmount <> 0), 'Voucher cannot be used with item on POS sale and that is not according to scenario.');
        POSActionScanVoucher2B.ProcessPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", SuggestedAmount, Sale, POSPaymentLine, SaleLine, false, ActionContext);
        NpRvVoucherMgt.IssueReturnVoucher(_POSSession, _VoucherTypeDefault.Code, VoucherAmount - SuggestedAmount, '', '', false, false, false);

        // [THEN] Get POS payment lines
        GetPOSPaymentLines(PaymentSaleLinePOS, ReturnVoucherPaymentSaleLinePOS, SalePOS, POSPaymentMethodOut.Code, NpRvVoucher."No.");

        // [THEN] Check if amounts on POS payment sale lines are calculated correctly
        Assert.IsTrue(PaymentSaleLinePOS."Amount Including VAT" = VoucherAmount, 'Voucher not applied correctly.');
        Assert.IsTrue(ReturnVoucherPaymentSaleLinePOS."Amount Including VAT" = SaleLinePOS."Amount Including VAT" - VoucherAmount, 'Voucher not applied correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherTwoItemsOneAddedToVoucherItemsOtherNotOnPOSSale()
    // [SCENARIO] Add two items to POS sale, one is in voucher items, other is not. Scan the voucher with amount higher than one on POS sale. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentMethodOut: Record "NPR POS Payment Method";
        PaymentSaleLinePOS: Record "NPR POS Sale Line";
        ReturnVoucherPaymentSaleLinePOS: Record "NPR POS Sale Line";
        SecondSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        POSActionScanVoucher2B: Codeunit "NPR POS Action Scan Voucher2B";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Sale: Codeunit "NPR POS Sale";
        SaleLine: Codeunit "NPR POS Sale Line";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        SuggestedAmount: Decimal;
        VoucherHasItemLimitation: Boolean;
        ActionContext: JsonObject;
    begin
        Initialize();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item2."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [GIVEN] Create two items in new POS transaction
        CreateTwoItemTransaction(500, 600);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetLast();
        POSSaleLine.GetCurrentSaleLine(SecondSaleLinePOS);

        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);

        // [THEN] Scan the voucher
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, SuggestedAmount);
        if SuggestedAmount > VoucherAmount then
            SuggestedAmount := VoucherAmount;
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);
        Assert.IsTrue(VoucherHasItemLimitation and (SuggestedAmount <> 0), 'Voucher cannot be used with item on POS sale and that is not according to scenario.');
        POSActionScanVoucher2B.ProcessPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", SuggestedAmount, Sale, POSPaymentLine, SaleLine, false, ActionContext);
        NpRvVoucherMgt.IssueReturnVoucher(_POSSession, _VoucherTypeDefault.Code, VoucherAmount - SuggestedAmount, '', '', false, false, false);

        // [THEN] Get POS payment lines
        GetPOSPaymentLines(PaymentSaleLinePOS, ReturnVoucherPaymentSaleLinePOS, SalePOS, POSPaymentMethodOut.Code, NpRvVoucher."No.");

        // [THEN] Check if amounts on POS payment sale lines are calculated correctly
        Assert.IsTrue(PaymentSaleLinePOS."Amount Including VAT" = VoucherAmount, 'Voucher not applied correctly.');
        Assert.IsTrue(ReturnVoucherPaymentSaleLinePOS."Amount Including VAT" = SecondSaleLinePOS."Amount Including VAT" - VoucherAmount, 'Voucher not applied correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherTwoItemsBothAddedToVoucherItemsOnPOSSale()
    // [SCENARIO] Add two items to POS sale, both in voucher items. Scan the voucher with amount higher than one on POS sale. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentMethodOut: Record "NPR POS Payment Method";
        PaymentSaleLinePOS: Record "NPR POS Sale Line";
        ReturnVoucherPaymentSaleLinePOS: Record "NPR POS Sale Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SecondSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        POSActionScanVoucher2B: Codeunit "NPR POS Action Scan Voucher2B";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Sale: Codeunit "NPR POS Sale";
        SaleLine: Codeunit "NPR POS Sale Line";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        SuggestedAmount: Decimal;
        VoucherHasItemLimitation: Boolean;
        ActionContext: JsonObject;
    begin
        Initialize();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item2."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [GIVEN] Create two items in new POS transaction
        CreateTwoItemTransaction(500, 600);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetFirst();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        POSSaleLine.SetLast();
        POSSaleLine.GetCurrentSaleLine(SecondSaleLinePOS);

        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);

        // [THEN] Scan the voucher
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, SuggestedAmount);
        if SuggestedAmount > VoucherAmount then
            SuggestedAmount := VoucherAmount;
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);
        Assert.IsTrue(VoucherHasItemLimitation and (SuggestedAmount <> 0), 'Voucher cannot be used with item on POS sale and that is not according to scenario.');
        POSActionScanVoucher2B.ProcessPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", SuggestedAmount, Sale, POSPaymentLine, SaleLine, false, ActionContext);
        NpRvVoucherMgt.IssueReturnVoucher(_POSSession, _VoucherTypeDefault.Code, VoucherAmount - SuggestedAmount, '', '', false, false, false);

        // [THEN] Get POS payment lines
        GetPOSPaymentLines(PaymentSaleLinePOS, ReturnVoucherPaymentSaleLinePOS, SalePOS, POSPaymentMethodOut.Code, NpRvVoucher."No.");

        // [THEN] Check if amounts on POS payment sale lines are calculated correctly
        Assert.IsTrue(PaymentSaleLinePOS."Amount Including VAT" = VoucherAmount, 'Voucher not applied correctly.');
        Assert.IsTrue(ReturnVoucherPaymentSaleLinePOS."Amount Including VAT" = SaleLinePOS."Amount Including VAT" + SecondSaleLinePOS."Amount Including VAT" - VoucherAmount, 'Voucher not applied correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanTwoVouchersWithItemAddedToVoucherItemsOnPOSSaleOverpayWithFirstVoucher()
    // [SCENARIO] Add an item to POS sale which is added to payment method linked to voucher. Scan first voucher with amount higher than one on POS sale. Scan second voucher. Check if second voucher can be scanned
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        POSPaymentMethodOut: Record "NPR POS Payment Method";
        SaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit "Assert";
        POSActionScanVoucher2B: Codeunit "NPR POS Action Scan Voucher2B";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        Sale: Codeunit "NPR POS Sale";
        SaleLine: Codeunit "NPR POS Sale Line";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        VoucherAmount: Decimal;
        SuggestedAmount: Decimal;
        VoucherHasItemLimitation: Boolean;
        ActionContext: JsonObject;
    begin
        Initialize();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [GIVEN] Create item in new POS transaction
        CreateItemTransaction(500);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetLast();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);

        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);

        // [THEN] Scan first voucher
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, SuggestedAmount);
        if SuggestedAmount > VoucherAmount then
            SuggestedAmount := VoucherAmount;
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);
        Assert.IsTrue(VoucherHasItemLimitation and (SuggestedAmount <> 0), 'Voucher cannot be used with item on POS sale and that is not according to scenario.');
        POSActionScanVoucher2B.ProcessPayment(_VoucherTypeDefault.Code, NpRvVoucher."Reference No.", SuggestedAmount, Sale, POSPaymentLine, SaleLine, false, ActionContext);
        NpRvVoucherMgt.IssueReturnVoucher(_POSSession, _VoucherTypeDefault.Code, VoucherAmount - SuggestedAmount, '', '', false, false, false);

        // [THEN] Try to scan second voucher
        POSActionScanVoucher2B.CalculateRemainingAmount(POSPaymentLine, _VoucherTypeDefault."Payment Type", POSPaymentMethodOut, SuggestedAmount);
        if SuggestedAmount > VoucherAmount then
            SuggestedAmount := VoucherAmount;
        VoucherHasItemLimitation := POSActionScanVoucher2B.VoucherHasItemFilterLimitation(NpRvVoucher);

        // [THEN] Check that second vocuher was not applied to sale
        Assert.IsTrue(VoucherHasItemLimitation and (SuggestedAmount = 0), 'Second voucher should not be appied to sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemNotAddedToVoucherItemsOnSalesOrder()
    // [SCENARIO] Add an item to sales order which is not added to payment method linked to voucher. Scan the voucher. Check if voucher can be used with item
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        Assert: Codeunit "Assert";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        VoucherCannotBeUsedWithItemsErr: Label 'Voucher cannot be used with items currently present on Sales Order.';
    begin
        Initialize();

        //Add random item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", '1000');

        // [GIVEN] Voucher created in POS transaction
        CreateVoucherInPOSTransaction(NpRvVoucher, 500, _VoucherTypeDefault.Code);

        // [THEN] Create sales order with one line
        CreateSalesOrder(SalesHeader, false);

        // [THEN] Redeem voucher on sales order
        asserterror NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        Assert.ExpectedError(VoucherCannotBeUsedWithItemsErr);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemAddedToVoucherItemsOnSalesOrder()
    // [SCENARIO] Add an item to sales order which is added to payment method linked to voucher. Scan the voucher. Check if voucher can be used with item
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        Assert: Codeunit "Assert";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        VoucherAmount: Decimal;
    begin
        Initialize();
        _Item."Unit Price" := 1000;
        _Item.Modify();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 500;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [THEN] Create sales order with one line
        CreateSalesOrder(SalesHeader, false);

        // [THEN] Redeem voucher on sales order and get payment line
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        MagentoPaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        MagentoPaymentLine.SetRange("Document Type", MagentoPaymentLine."Document Type"::Order);
        MagentoPaymentLine.SetRange("Document No.", SalesHeader."No.");
        MagentoPaymentLine.SetRange("Payment Type", MagentoPaymentLine."Payment Type"::Voucher);
        MagentoPaymentLine.SetRange("No.", NpRvVoucher."Reference No.");
        MagentoPaymentLine.FindFirst();

        // [THEN] Check if voucher redeemed successfully
        Assert.IsTrue(MagentoPaymentLine.Amount = VoucherAmount, 'Voucher not redeemed correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemAddedToVoucherItemsOnSalesOrderOverpayWithVoucher()
    // [SCENARIO] Add an item to sales order which is added to payment method linked to voucher. Scan the voucher with amount higher than one on sales order. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        ReturnVoucherMagentoPaymentLine: Record "NPR Magento Payment Line";
        ItemSaleLine: Record "Sales Line";
        Assert: Codeunit "Assert";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        VoucherAmount: Decimal;
    begin
        Initialize();
        _Item."Unit Price" := 500;
        _Item.Modify();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [THEN] Create sales order with one line
        CreateSalesOrder(SalesHeader, false);

        ItemSaleLine.SetRange("Document Type", ItemSaleLine."Document Type"::Order);
        ItemSaleLine.SetRange("Document No.", SalesHeader."No.");
        ItemSaleLine.SetRange(Type, ItemSaleLine.Type::Item);
        ItemSaleLine.SetRange("No.", _Item."No.");
        ItemSaleLine.CalcSums("Amount Including VAT");

        // [THEN] Redeem voucher on sales order
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        // [THEN] Get payment lines
        GetSalesOrderPaymentLines(MagentoPaymentLine, ReturnVoucherMagentoPaymentLine, SalesHeader."No.", NpRvVoucher."Reference No.");

        // [THEN] Check if voucher redeemed successfully
        Assert.IsTrue(MagentoPaymentLine."Requested Amount" = ItemSaleLine."Amount Including VAT", 'Voucher not redeemed correctly.');
        Assert.IsTrue(ReturnVoucherMagentoPaymentLine.Amount = -(MagentoPaymentLine.Amount - ItemSaleLine."Amount Including VAT"), 'Voucher not redeemed correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemAddedOtherItemNotAddedToVoucherItemsOnSalesOrder()
    // [SCENARIO] Add items to sales order. One is added to payment method linked to voucher, other is not. Scan the voucher. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        ReturnVoucherMagentoPaymentLine: Record "NPR Magento Payment Line";
        ItemSaleLine: Record "Sales Line";
        Assert: Codeunit "Assert";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        VoucherAmount: Decimal;
    begin
        Initialize();
        _Item."Unit Price" := 500;
        _Item.Modify();
        _Item2."Unit Price" := 500;
        _Item2.Modify();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [THEN] Create sales order with 2 lines. Second line item is not in voucher items
        CreateSalesOrder(SalesHeader, true);

        ItemSaleLine.SetRange("Document Type", ItemSaleLine."Document Type"::Order);
        ItemSaleLine.SetRange("Document No.", SalesHeader."No.");
        ItemSaleLine.SetRange(Type, ItemSaleLine.Type::Item);
        ItemSaleLine.SetRange("No.", _Item."No.");
        ItemSaleLine.CalcSums("Amount Including VAT");

        // [THEN] Redeem voucher on sales order
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        // [THEN] Get payment lines
        GetSalesOrderPaymentLines(MagentoPaymentLine, ReturnVoucherMagentoPaymentLine, SalesHeader."No.", NpRvVoucher."Reference No.");

        // [THEN] Check if voucher redeemed successfully
        Assert.IsTrue(MagentoPaymentLine."Requested Amount" = ItemSaleLine."Amount Including VAT", 'Voucher not redeemed correctly.');
        Assert.IsTrue(ReturnVoucherMagentoPaymentLine.Amount = -(MagentoPaymentLine.Amount - ItemSaleLine."Amount Including VAT"), 'Voucher not redeemed correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithTwoItemsAddedToVoucherItemsOnSalesOrder()
    // [SCENARIO] Add items to sales order, both of them in voucher items. Scan the voucher. Check if voucher redeemed correctly
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        ReturnVoucherMagentoPaymentLine: Record "NPR Magento Payment Line";
        ItemSaleLine: Record "Sales Line";
        Assert: Codeunit "Assert";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        VoucherAmount: Decimal;
    begin
        Initialize();
        _Item."Unit Price" := 500;
        _Item.Modify();
        _Item2."Unit Price" := 600;
        _Item2.Modify();

        //Add items to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item2."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [THEN] Create sales order with 2 lines
        CreateSalesOrder(SalesHeader, true);

        ItemSaleLine.SetRange("Document Type", ItemSaleLine."Document Type"::Order);
        ItemSaleLine.SetRange("Document No.", SalesHeader."No.");
        ItemSaleLine.SetRange(Type, ItemSaleLine.Type::Item);
        ItemSaleLine.CalcSums("Amount Including VAT");

        // [THEN] Redeem voucher on sales order
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        // [THEN] Get payment lines
        GetSalesOrderPaymentLines(MagentoPaymentLine, ReturnVoucherMagentoPaymentLine, SalesHeader."No.", NpRvVoucher."Reference No.");

        // [THEN] Check if voucher redeemed successfully
        Assert.IsTrue(MagentoPaymentLine."Requested Amount" = ItemSaleLine."Amount Including VAT", 'Voucher not redeemed correctly.');
        Assert.IsTrue(ReturnVoucherMagentoPaymentLine.Amount = -(MagentoPaymentLine.Amount - ItemSaleLine."Amount Including VAT"), 'Voucher not redeemed correctly.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ScanVoucherWithItemAddedToVoucherItemsOnSalesOrderOverpayWithVoucherPostOrderCreateMemoPostMemo()
    // [SCENARIO] Add an item to sales order which is added to payment method linked to voucher. Scan the voucher with amount higher than one on sales order. 
    //            Check if payment lines are created correctly. Post sales order. Create credit memo from posted sales invoice. Post credit memo.
    //            Check if payment line on credit memo is created correctly.
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        CreditMemoSalesHeader: Record "Sales Header";
        SalesHeaderMagentoPaymentLine: Record "NPR Magento Payment Line";
        SalesHeaderReturnVoucherMagentoPaymentLine: Record "NPR Magento Payment Line";
        SalesCrMemoMagentoPaymentLine: Record "NPR Magento Payment Line";
        ItemSaleLine: Record "Sales Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        Assert: Codeunit "Assert";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        SalesPost: Codeunit "Sales-Post";
        VoucherAmount: Decimal;
    begin
        Initialize();
        _Item."Unit Price" := 500;
        _Item.Modify();

        // Delete all sales order in case that random functions are creating duplicate data
        SalesHeader.DeleteAll();

        //Add item to voucher items
        AddItemToVoucherItems(_VoucherTypeDefault."Payment Type", _Item."No.");

        // [GIVEN] Voucher created in POS transaction
        VoucherAmount := 2000;
        CreateVoucherInPOSTransaction(NpRvVoucher, VoucherAmount, _VoucherTypeDefault.Code);

        // [THEN] Create sales order with one line
        CreateSalesOrder(SalesHeader, false);

        ItemSaleLine.SetRange("Document Type", ItemSaleLine."Document Type"::Order);
        ItemSaleLine.SetRange("Document No.", SalesHeader."No.");
        ItemSaleLine.SetRange(Type, ItemSaleLine.Type::Item);
        ItemSaleLine.SetRange("No.", _Item."No.");
        ItemSaleLine.CalcSums("Amount Including VAT");

        // [THEN] Redeem voucher on sales order
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        // [THEN] Get payment lines
        GetSalesOrderPaymentLines(SalesHeaderMagentoPaymentLine, SalesHeaderReturnVoucherMagentoPaymentLine, SalesHeader."No.", NpRvVoucher."Reference No.");

        // [THEN] Check if voucher redeemed successfully
        Assert.IsTrue(SalesHeaderMagentoPaymentLine."Requested Amount" = ItemSaleLine."Amount Including VAT", 'Voucher not redeemed correctly.');
        Assert.IsTrue(SalesHeaderReturnVoucherMagentoPaymentLine.Amount = -(SalesHeaderMagentoPaymentLine.Amount - ItemSaleLine."Amount Including VAT"), 'Voucher not redeemed correctly.');

        // [THEN] Post sales order and get posted sales invoice
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesHeader.Modify();
        SalesPost.Run(SalesHeader);
        SalesInvoiceHeader.FindLast();

        // [THEN] Create sales credit memo from posted sales invoice
        CreateCreditMemoDocument(SalesInvoiceHeader, CreditMemoSalesHeader, Enum::"Sales Document Type"::"Credit Memo");

        // [THEN] Post sales credit memo and get payment line
        SalesPost.Run(CreditMemoSalesHeader);
        SalesCrMemoHeader.FindLast();
        SalesCrMemoMagentoPaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        SalesCrMemoMagentoPaymentLine.SetRange("Document Type", SalesCrMemoMagentoPaymentLine."Document Type"::Quote);
        SalesCrMemoMagentoPaymentLine.SetRange("Document No.", SalesCrMemoHeader."No.");
        SalesCrMemoMagentoPaymentLine.SetRange("Payment Type", SalesCrMemoMagentoPaymentLine."Payment Type"::Voucher);
        SalesCrMemoMagentoPaymentLine.FindFirst();

        // [THEN] Check if voucher amount on credit memo is the same as on the sales order
        Assert.IsTrue(SalesHeaderMagentoPaymentLine."Requested Amount" = SalesCrMemoMagentoPaymentLine.Amount, 'Payment line on posted sales credit memo not created correctly');
    end;

    local procedure EndSaleAndCheckRetailVoucherEntriesAmount(SalePOS: Record "NPR POS Sale"; VoucherAmount: Decimal; Quantity: Integer)
    var
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
        SaleLinePOS: Record "NPR POS Sale Line";
        Assert: Codeunit "Assert";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        TransactionEnded: Boolean;
    begin
        // [GIVEN] The amount to be paid for transaction
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.CalcSums("Amount Including VAT");

        // [THEN] End sale
        TransactionEnded := LibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethodCash.Code, SaleLinePOS."Amount Including VAT", '');
        Assert.IsTrue(TransactionEnded, 'Transaction end not according to test scenario.');

        // [THEN] Retail voucher entry should exist with correct amount
        NpRvVoucherEntry.SetRange("Voucher Type", _VoucherTypeDefault.Code);
        NpRvVoucherEntry.SetRange("Entry Type", NpRvVoucherEntry."Entry Type"::"Issue Voucher");
        NpRvVoucherEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        NpRvVoucherEntry.CalcSums(Amount);
        Assert.AreNearlyEqual(NpRvVoucherEntry.Amount, VoucherAmount * Quantity, 0.1, 'Voucher Amount not according to test scenario');
    end;

    local procedure ChangeGLAccountNoVAT(GLAccountNo: Code[20])
    var
        GLAccount: Record "G/L Account";
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        if not GLAccount.Get(GLAccountNo) then
            exit;
        if not VATPostingSetup.Get(GLAccount."VAT Bus. Posting Group", GLAccount."VAT Prod. Posting Group") then
            exit;
        VATPostingSetup.Validate("VAT %", 0);
        VATPostingSetup.Modify(true);
    end;

    local procedure AddItemToVoucherItems(POSPaymentMethodCode: Code[10]; ItemNo: Code[20])
    var
        POSPaymentMethodItem: Record "NPR POS Payment Method Item";
        LineNo: Integer;
    begin
        LineNo := 10000;
        POSPaymentMethodItem.SetRange("POS Payment Method Code", POSPaymentMethodCode);
        if POSPaymentMethodItem.FindLast() then
            LineNo := POSPaymentMethodItem."Line No." + 10000;
        POSPaymentMethodItem.Init();
        POSPaymentMethodItem."POS Payment Method Code" := POSPaymentMethodCode;
        POSPaymentMethodItem."Line No." := LineNo;
        POSPaymentMethodItem.Type := POSPaymentMethodItem.Type::Item;
        POSPaymentMethodItem."No." := ItemNo;
        POSPaymentMethodItem.Insert();
    end;

    local procedure CreateSalesOrder(var SalesHeader: Record "Sales Header"; TwoItemsInSalesOrder: Boolean)
    var
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
    begin
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, '');
        LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, _Item."No.", 1);
        if TwoItemsInSalesOrder then
            LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, _Item2."No.", 1);
    end;

    local procedure CreateCurrencyWithExchangeRate(var Currency: Record Currency; ExchangeRate: Decimal)
    var
        LibraryERM: Codeunit "Library - ERM";
    begin
        repeat
            LibraryERM.CreateCurrency(Currency);
        until Currency.Code <> _GLSetup."LCY Code"; // Ensure that the created currency is different than LCY
        Currency.InitRoundingPrecision();
        Currency.Modify();

        LibraryERM.CreateExchangeRate(Currency.Code, WorkDate(), ExchangeRate, ExchangeRate);
    end;

    local procedure EnsureValidSalesGeneralPostingSetupCreated(GenBusPostingGroup: Code[20]; GenProdPostingGroup: Code[20])
    var
        GeneralPostingSetup: Record "General Posting Setup";
        LibraryERM: Codeunit "Library - ERM";
    begin
        GeneralPostingSetup."Gen. Bus. Posting Group" := GenBusPostingGroup;
        GeneralPostingSetup."Gen. Prod. Posting Group" := GenProdPostingGroup;
        if not GeneralPostingSetup.Find() then begin
            GeneralPostingSetup.Init();
            GeneralPostingSetup.Insert();
        end;
        LibraryERM.SetGeneralPostingSetupSalesAccounts(GeneralPostingSetup);
        GeneralPostingSetup.Modify();
    end;

    local procedure EnsureValidSalesVATPostingSetupCreated(VATBusPostingGroup: Code[20]; VATProdPostingGroup: Code[20])
    var
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        LibraryPOSMasterData.CreateVATPostingSetupForSaleItem(VATBusPostingGroup, VATProdPostingGroup);
    end;

    local procedure CreateAndPostSalesOrderWithNewVoucher(var SalesHeader: Record "Sales Header"; CurrencyCode: Code[10]; VoucherAmountFCY: Decimal; VoucherTypeCode: Code[20]) VoucherNo: Code[20]
    var
        Customer: Record Customer;
        GLAccount: Record "G/L Account";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvVoucherType: Record "NPR NpRv Voucher Type";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        VoucherQty: Decimal;
    begin
        // Create customer
        LibrarySales.CreateCustomer(Customer);

        // Create sales order with currency
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, Customer."No.");
        SalesHeader.Validate("Currency Code", CurrencyCode);
        SalesHeader.Validate("Prices Including VAT", true);
        SalesHeader.Modify(true);

        // Issue voucher on sales order
        NpRvVoucherType.Get(VoucherTypeCode);
        GLAccount.Get(NpRvVoucherType."Account No.");
        EnsureValidSalesGeneralPostingSetupCreated(SalesHeader."Gen. Bus. Posting Group", GLAccount."Gen. Prod. Posting Group");
        EnsureValidSalesVATPostingSetupCreated(SalesHeader."VAT Bus. Posting Group", GLAccount."VAT Prod. Posting Group");

#pragma warning disable AA0139
        VoucherNo := NpRvSalesDocMgt.IssueVoucher(SalesHeader, NpRvVoucherType);
#pragma warning restore AA0139

        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.FindLast();
        SalesLine.Validate("Unit Price", VoucherAmountFCY);
        SalesLine.Modify(true);

        // Post the sales order
        LibrarySales.PostSalesDocument(SalesHeader, true, true);
    end;

    local procedure CreateAndPostSalesOrderWithVoucherRedemption(var SalesHeader: Record "Sales Header"; var NpRvVoucher: Record "NPR NpRv Voucher"; CurrencyCode: Code[10]; OrderAmountFCY: Decimal)
    var
        Customer: Record Customer;
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
    begin
        // Create customer
        LibrarySales.CreateCustomer(Customer);

        // Create sales order with currency
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, Customer."No.");
        SalesHeader.Validate("Currency Code", CurrencyCode);
        SalesHeader.Validate("Prices Including VAT", true);
        SalesHeader.Modify(true);

        // Create item line
        EnsureValidSalesGeneralPostingSetupCreated(SalesHeader."Gen. Bus. Posting Group", _Item."Gen. Prod. Posting Group");
        EnsureValidSalesVATPostingSetupCreated(SalesHeader."VAT Bus. Posting Group", _Item."VAT Prod. Posting Group");
        LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, _Item."No.", 1);
        SalesLine.Validate("Unit Price", OrderAmountFCY);
        SalesLine.Modify(true);

        // Redeem voucher
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvVoucher."Reference No.");

        // Post the sales order
        LibrarySales.PostSalesDocument(SalesHeader, true, true);
    end;

#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
    local procedure CreateAndProcessEcommerceSalesOrderWithVoucherRedemption(NpRvVoucher: Record "NPR NpRv Voucher"; CurrencyCode: Code[10]; OrderAmountFCY: Decimal; ExpectedReservationAmountLCY: Decimal)
    var
        Customer: Record Customer;
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        SalesHeader: Record "Sales Header";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
        LibEcommerce: Codeunit "NPR Library Ecommerce";
        LibraryRandom: Codeunit "Library - Random";
        LibrarySales: Codeunit "Library - Sales";
        SalesPost: Codeunit "Sales-Post";
        Assert: Codeunit "Assert";
        ExternalNo: Code[20];
    begin
        if not IncEcomSalesDocSetup.Get() then begin
            IncEcomSalesDocSetup.Init();
            IncEcomSalesDocSetup.Insert();
        end;
        IncEcomSalesDocSetup."Customer Mapping" := IncEcomSalesDocSetup."Customer Mapping"::"Customer No.";
        IncEcomSalesDocSetup.Modify();

        LibrarySales.CreateCustomer(Customer);
        EnsureValidSalesGeneralPostingSetupCreated(Customer."Gen. Bus. Posting Group", _Item."Gen. Prod. Posting Group");
        EnsureValidSalesVATPostingSetupCreated(Customer."VAT Bus. Posting Group", _Item."VAT Prod. Posting Group");

        ExternalNo := CopyStr(StrSubStNo('TEST-VOUCHER-%1', LibraryRandom.RandIntInRange(100000, 999999)), 1, 20);
        LibEcommerce.InsertEcomDocumentWithVoucherPayment(ExternalNo, _Item."No.", Customer."No.", CurrencyCode, NpRvVoucher, OrderAmountFCY, EcomSalesHeader);

        EcomSalesHeader.Find();
        if EcomSalesHeader."Creation Status" <> EcomSalesHeader."Creation Status"::Created then begin
            EcomSalesDocProcess.SetShowError(true);
            EcomSalesDocProcess.Run(EcomSalesHeader);
        end;

        SalesHeader.SetRange("Document Type", SalesHeader."Document Type"::Order);
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        Assert.IsTrue(SalesHeader.FindFirst(), 'A sales order should have been created from the ecom document.');

        // [THEN] While the order is open, the voucher reservation/payment line is stored in LCY (~200), never the FCY payment amount.
        // Pins the InsertPaymentLineVoucher invariant: the voucher "Reserved Amount" flowfield stays LCY, so it cannot be over-redeemed concurrently.
        NpRvSalesLine.SetRange("Voucher No.", NpRvVoucher."No.");
        NpRvSalesLine.SetRange(Type, NpRvSalesLine.Type::Payment);
        NpRvSalesLine.SetRange(Posted, false);
        Assert.IsTrue(NpRvSalesLine.FindFirst(), 'An open voucher reservation/payment line should exist on the created sales order.');
        Assert.AreNearlyEqual(ExpectedReservationAmountLCY, NpRvSalesLine.Amount, 0.02, 'The voucher reservation must be stored in LCY (~200), not the FCY payment amount.');

        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesPost.Run(SalesHeader);
    end;

    local procedure CreateMinimalEcomStore(): Code[20]
    var
        EcomStore: Record "NPR NpEc Store";
    begin
        if not EcomStore.Get('TEST') then begin
            EcomStore.Init();
            EcomStore.Code := 'TEST';
            EcomStore.Name := 'Test Ecommerce Store';
            EcomStore."Location Code" := _POSStore."Location Code";
            EcomStore.Insert(true);
        end;
        exit(EcomStore.Code);
    end;
#endif

    local procedure DeleteVoucherItemsDefaultVoucher(POSPaymentMethodCode: Code[10])
    var
        POSPaymentMethodItem: Record "NPR POS Payment Method Item";
    begin
        POSPaymentMethodItem.SetRange("POS Payment Method Code", POSPaymentMethodCode);
        POSPaymentMethodItem.DeleteAll();
    end;

    local procedure GetPOSPaymentLines(var PaymentSaleLinePOS: Record "NPR POS Sale Line"; var ReturnVoucherPaymentSaleLinePOS: Record "NPR POS Sale Line";
                                        SalePOS: Record "NPR POS Sale"; POSPaymentMethodCode: Code[10]; VoucherNo: Code[20])
    begin
        PaymentSaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        PaymentSaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        PaymentSaleLinePOS.SetRange(Date, SalePOS.Date);
        PaymentSaleLinePOS.SetRange("Line Type", PaymentSaleLinePOS."Line Type"::"POS Payment");
        PaymentSaleLinePOS.SetRange("No.", POSPaymentMethodCode);
        PaymentSaleLinePOS.SetRange("Discount Code", VoucherNo);
        PaymentSaleLinePOS.FindFirst();

        ReturnVoucherPaymentSaleLinePOS.CopyFilters(PaymentSaleLinePOS);
        ReturnVoucherPaymentSaleLinePOS.SetRange("No.");
        ReturnVoucherPaymentSaleLinePOS.SetRange("Discount Code");
        ReturnVoucherPaymentSaleLinePOS.SetFilter("Amount Including VAT", '<%1', 0);
        ReturnVoucherPaymentSaleLinePOS.FindFirst();
    end;

    local procedure GetSalesOrderPaymentLines(var MagentoPaymentLine: Record "NPR Magento Payment Line"; var ReturnVoucherMagentoPaymentLine: Record "NPR Magento Payment Line"; DocumentNo: Code[20]; VoucherReferenceNo: Text[50])
    begin
        MagentoPaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        MagentoPaymentLine.SetRange("Document Type", MagentoPaymentLine."Document Type"::Order);
        MagentoPaymentLine.SetRange("Document No.", DocumentNo);
        MagentoPaymentLine.SetRange("Payment Type", MagentoPaymentLine."Payment Type"::Voucher);
        MagentoPaymentLine.SetRange("No.", VoucherReferenceNo);
        MagentoPaymentLine.FindFirst();

        ReturnVoucherMagentoPaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        ReturnVoucherMagentoPaymentLine.SetRange("Document Type", ReturnVoucherMagentoPaymentLine."Document Type"::Order);
        ReturnVoucherMagentoPaymentLine.SetRange("Document No.", DocumentNo);
        ReturnVoucherMagentoPaymentLine.SetRange("Payment Type", ReturnVoucherMagentoPaymentLine."Payment Type"::Voucher);
        ReturnVoucherMagentoPaymentLine.FindLast();
    end;

    local procedure CreateCreditMemoDocument(var SalesInvoiceHeader: Record "Sales Invoice Header"; var SalesHeader: Record "Sales Header"; DocumentType: Enum "Sales Document Type")
    var
        CopyDocMgt: Codeunit "Copy Document Mgt.";
    begin
        Clear(SalesHeader);
        SalesHeader."No." := '';
        SalesHeader."Document Type" := DocumentType;
        SalesHeader.SetAllowSelectNoSeries();
        SalesHeader.Insert(true);

        CopyDocMgt.SetPropertiesForCreditMemoCorrection();

        CopyDocMgt.CopySalesDocForInvoiceCancelling(SalesInvoiceHeader."No.", SalesHeader);
    end;

    #region Voucher dates in the Entra app time zone

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DefaultStart_WebserviceSessionWithAppZone_IsMidnightOfTodayInAppZone()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        TimeZoneId: Text[180];
        NowBefore: DateTime;
        NowAfter: DateTime;
        DefaultStartInZoneLbl: Label 'S3.b: default start in zone %1', Locked = true, Comment = '%1 = time zone id';
    begin
        // [SCENARIO] A new voucher with a default start in a web service session gets 00:00 of the current date in the Entra app zone, stored in UTC.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S3.b: a voucher type with no fixed start and no valid period, and an Entra app zone whose date differs from the UTC date now (UTC+14 from 10:00 UTC, else UTC-12)
        CreateDateVoucherType(VoucherType, 0DT, 0DT, '', false);
        TimeZoneId := PickZoneWhoseDateDiffersFromUtc(CurrentDateTime());

        // [WHEN] The voucher is created in a web service session whose Entra app has that zone
        NowBefore := CurrentDateTime();
        InitVoucherInWebServiceZone(VoucherType, TimeZoneId, Voucher);
        NowAfter := CurrentDateTime();

        // [THEN] The start is 00:00 of the current date in the app zone, in UTC
        AssertMomentIsOneOf(Voucher."Starting Date", StartOfZoneDay(NowBefore, TimeZoneId), StartOfZoneDay(NowAfter, TimeZoneId), StrSubstNo(DefaultStartInZoneLbl, TimeZoneId));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DefaultStart_WebserviceSessionWithBlankAppZone_IsMidnightOfSessionToday()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        SessionMidnightBefore: DateTime;
        SessionMidnightAfter: DateTime;
    begin
        // [SCENARIO] A new voucher with a default start in a web service session whose Entra app has a blank zone keeps the start of today: 00:00 of the session date.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S3.d: a voucher type with no fixed start, and an Entra app row of the session user with a blank Time Zone
        CreateDateVoucherType(VoucherType, 0DT, 0DT, '', false);

        // [WHEN] The voucher is created in a web service session
        SessionMidnightBefore := CreateDateTime(Today(), 0T);
        InitVoucherInWebServiceZone(VoucherType, '', Voucher);
        SessionMidnightAfter := CreateDateTime(Today(), 0T);

        // [THEN] The start is 00:00 of the session date
        AssertDefaultStartIsSessionMidnight(Voucher, SessionMidnightBefore, SessionMidnightAfter, 'S3.d');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DefaultStart_UserSession_IsMidnightOfSessionToday()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        SessionMidnightBefore: DateTime;
        SessionMidnightAfter: DateTime;
    begin
        // [SCENARIO] A new voucher with a default start in a user session keeps the start of today: 00:00 of the session date.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S3.e: a voucher type with no fixed start, in the test session, and an Entra app row of the session user with the zone Romance Standard Time, which a user session ignores
        CreateDateVoucherType(VoucherType, 0DT, 0DT, '', false);
        LibraryTimeZone.SetEntraAppTimeZone(RomanceTimeZoneId());

        // [WHEN] The voucher is created
        SessionMidnightBefore := CreateDateTime(Today(), 0T);
        NpRvVoucherMgt.InitVoucher(VoucherType, NewVoucherNo(), NewReferenceNo(), 0DT, false, Voucher);
        SessionMidnightAfter := CreateDateTime(Today(), 0T);

        // [THEN] The start is 00:00 of the session date
        AssertDefaultStartIsSessionMidnight(Voucher, SessionMidnightBefore, SessionMidnightAfter, 'S3.e');
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DefaultEnd_FixedTypeStartInAppZone_AddsValidPeriodToLocalDate()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        Assert: Codeunit Assert;
        Year: Integer;
    begin
        // [SCENARIO] The default end from the valid period is the local date of the start in the app zone plus the period, at the local time of the start, stored in UTC.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S4.b in the current year: a voucher type with the fixed start 01.02 23:00 UTC (00:00 Danish winter time on 02.02), no fixed end and a valid period of 4 months
        Year := LibraryTimeZone.CurrentYear();
        CreateDateVoucherType(VoucherType, LibraryTimeZone.UtcMomentOn(DMY2Date(1, 2, Year), '23:00:00'), 0DT, '<4M>', false);

        // [WHEN] The voucher is created in a web service session whose Entra app has the zone Romance Standard Time
        InitVoucherInWebServiceZone(VoucherType, RomanceTimeZoneId(), Voucher);

        // [THEN] The end is 00:00 Danish summer time on 02.06
        Assert.AreEqual(Format(LibraryTimeZone.UtcMomentOn(DMY2Date(1, 6, Year), '22:00:00'), 0, 9), Format(Voucher."Ending Date", 0, 9), 'S4.b: default end of a fixed type start plus 4 months in Romance Standard Time');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FixedTypeStart_WebserviceSessionWithAppZone_KeepsFixedMoment()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] A fixed start of the voucher type stays the same moment when the voucher is created in a web service session with an app zone.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S5.a: a voucher type with the fixed start 2026-12-31T23:00:00Z
        CreateDateVoucherType(VoucherType, UtcMoment('2026-12-31T23:00:00Z'), 0DT, '', false);

        // [WHEN] The voucher is created in a web service session whose Entra app has the zone Romance Standard Time
        InitVoucherInWebServiceZone(VoucherType, RomanceTimeZoneId(), Voucher);

        // [THEN] The start is the fixed moment
        Assert.AreEqual(Format(UtcMoment('2026-12-31T23:00:00Z'), 0, 9), Format(Voucher."Starting Date", 0, 9), 'S5.a: fixed type start');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FixedTypeEnd_WebserviceSessionWithAppZone_KeepsFixedMoment()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] A fixed end of the voucher type stays the same moment, also when the type has a valid period, in a web service session with an app zone.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S5.b: a voucher type with the fixed end 2027-12-31T23:00:00Z, no fixed start and a valid period of 6 months
        CreateDateVoucherType(VoucherType, 0DT, UtcMoment('2027-12-31T23:00:00Z'), '<6M>', false);

        // [WHEN] The voucher is created in a web service session whose Entra app has the zone Romance Standard Time
        InitVoucherInWebServiceZone(VoucherType, RomanceTimeZoneId(), Voucher);

        // [THEN] The end is the fixed moment
        Assert.AreEqual(Format(UtcMoment('2027-12-31T23:00:00Z'), 0, 9), Format(Voucher."Ending Date", 0, 9), 'S5.b: fixed type end');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TopUpEnd_WebserviceSessionWithAppZone_AddsValidPeriodToLocalNow()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        ValidPeriod: DateFormula;
        TimeZoneId: Text[180];
        NowBefore: DateTime;
        NowAfter: DateTime;
        TopUpEndInZoneLbl: Label 'S6.a: top-up end in zone %1', Locked = true, Comment = '%1 = time zone id';
    begin
        // [SCENARIO] A top-up that extends the end in a web service session with an app zone sets the end to the current local date and time in that zone plus the valid period, stored in UTC.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S6.a: a voucher whose type extends the end on top-up with a valid period of 6 months, in a web service session whose Entra app has the zone Romance Standard Time
        Evaluate(ValidPeriod, '<6M>');
        CreateTopUpVoucher(Voucher);
        TimeZoneId := RomanceTimeZoneId();
        LibraryTimeZone.SetSessionEntraAppTimeZone(TimeZoneId);

        // [WHEN] The voucher is topped up
        TopUpOnOneDate(Voucher, ValidPeriod, TimeZoneId, NowBefore, NowAfter);
        Voucher.Get(Voucher."No.");

        // [THEN] The end is the local date and time of the top-up plus 6 months, with the zone offset of that local moment
        AssertMomentBetween(Voucher."Ending Date", ZoneLocalEnd(ValidPeriod, NowBefore, TimeZoneId), ZoneLocalEnd(ValidPeriod, NowAfter, TimeZoneId), StrSubstNo(TopUpEndInZoneLbl, TimeZoneId));
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TopUpEnd_WebserviceSessionWithBlankAppZone_AddsValidPeriodToSessionNow()
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        ValidPeriod: DateFormula;
        NowBefore: DateTime;
        NowAfter: DateTime;
    begin
        // [SCENARIO] A top-up that extends the end in a web service session whose Entra app has a blank zone keeps the end of today: the session date plus the valid period, at the session time.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] S6.b: a voucher whose type extends the end on top-up with a valid period of 6 months, in a web service session whose Entra app row has a blank Time Zone
        Evaluate(ValidPeriod, '<6M>');
        CreateTopUpVoucher(Voucher);
        LibraryTimeZone.SetSessionEntraAppTimeZone('');

        // [WHEN] The voucher is topped up
        TopUpOnOneDate(Voucher, ValidPeriod, '', NowBefore, NowAfter);
        Voucher.Get(Voucher."No.");

        // [THEN] The end is the session date and time of the top-up plus 6 months
        AssertMomentBetween(
            Voucher."Ending Date",
            CreateDateTime(CalcDate(ValidPeriod, DT2Date(NowBefore)), DT2Time(NowBefore)),
            CreateDateTime(CalcDate(ValidPeriod, DT2Date(NowAfter)), DT2Time(NowAfter)),
            'S6.b: top-up end with a blank app zone');
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IssueVoucher_WebserviceSessionWithAppZone_PostsIssueEntryOnLocalDate()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        LibraryUtility: Codeunit "Library - Utility";
    begin
        // [SCENARIO] A voucher issued by IssueVoucher in a web service session whose Entra app has a zone gets its issue entry on the current date in that zone.
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        // [GIVEN] A voucher type with no fixed start and a number series, and the Entra app zones UTC+14 and UTC-12: their dates differ at every moment, so at least one of them differs from the session date
        CreateDateVoucherType(VoucherType, 0DT, 0DT, '', false);
        VoucherType."No. Series" := LibraryUtility.GetGlobalNoSeriesCode();
        VoucherType.Modify();

        // [WHEN] A voucher of that type is issued with the amount 100 in a web service session whose Entra app has each zone
        // [THEN] The issue entry of each voucher is posted on the current date in its app zone
        IssueVoucherInZoneAndAssertPostingDate(VoucherType, 'Line Islands Standard Time');
        IssueVoucherInZoneAndAssertPostingDate(VoucherType, 'Dateline Standard Time');
    end;

    local procedure IssueVoucherInZoneAndAssertPostingDate(VoucherType: Record "NPR NpRv Voucher Type"; TimeZoneId: Text[180])
    var
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        Assert: Codeunit Assert;
        ReferenceNo: Text[50];
        ZoneDateBefore: Date;
        ZoneDateAfter: Date;
        ExpectedPostingDate: Date;
        IssueEntryPostingDateLbl: Label 'Issue entry posting date of a voucher issued in zone %1 with the start %2', Locked = true, Comment = '%1 = time zone id, %2 = voucher start in UTC';
    begin
        ReferenceNo := NewReferenceNo();
        LibraryTimeZone.SetSessionEntraAppTimeZone(TimeZoneId);
        ZoneDateBefore := ZoneDate(CurrentDateTime(), TimeZoneId);
        NpRvVoucherMgt.IssueVoucher(VoucherType.Code, ReferenceNo, 100);
        ZoneDateAfter := ZoneDate(CurrentDateTime(), TimeZoneId);
        LibraryTimeZone.ClearSessionEntraAppTimeZone();

        Voucher.SetRange("Reference No.", ReferenceNo);
        Voucher.FindFirst();
        VoucherEntry.SetRange("Voucher No.", Voucher."No.");
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::"Issue Voucher");
        VoucherEntry.FindFirst();
        ExpectedPostingDate := ZoneDateBefore;
        if VoucherEntry."Posting Date" = ZoneDateAfter then
            ExpectedPostingDate := ZoneDateAfter;
        Assert.AreEqual(ExpectedPostingDate, VoucherEntry."Posting Date", StrSubstNo(IssueEntryPostingDateLbl, TimeZoneId, Format(Voucher."Starting Date", 0, 9)));
    end;

    local procedure CreateDateVoucherType(var VoucherType: Record "NPR NpRv Voucher Type"; StartingDate: DateTime; EndingDate: DateTime; ValidPeriodText: Text; TopUpExtendsEndingDate: Boolean)
    var
        LibraryUtility: Codeunit "Library - Utility";
    begin
        VoucherType.Init();
        VoucherType.Code := LibraryUtility.GenerateRandomCode20(VoucherType.FieldNo(Code), Database::"NPR NpRv Voucher Type");
        VoucherType.Description := VoucherType.Code;
        VoucherType."Starting Date" := StartingDate;
        VoucherType."Ending Date" := EndingDate;
        if ValidPeriodText <> '' then
            Evaluate(VoucherType."Valid Period", ValidPeriodText);
        VoucherType."Top-up Extends Ending Date" := TopUpExtendsEndingDate;
        VoucherType."Allow Top-up" := TopUpExtendsEndingDate;
        VoucherType.Insert();
    end;

    local procedure CreateTopUpVoucher(var Voucher: Record "NPR NpRv Voucher")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
    begin
        CreateDateVoucherType(VoucherType, 0DT, 0DT, '<6M>', true);
        Voucher.Init();
        Voucher."No." := NewVoucherNo();
        Voucher."Voucher Type" := VoucherType.Code;
        Voucher."Reference No." := NewReferenceNo();
        Voucher."Allow Top-up" := true;
        Voucher.Insert(true);
    end;

    local procedure InitVoucherInWebServiceZone(VoucherType: Record "NPR NpRv Voucher Type"; TimeZoneId: Text[180]; var Voucher: Record "NPR NpRv Voucher")
    var
        LibraryTimeZone: Codeunit "NPR Library - Time Zone";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        LibraryTimeZone.SetSessionEntraAppTimeZone(TimeZoneId);
        NpRvVoucherMgt.InitVoucher(VoucherType, NewVoucherNo(), NewReferenceNo(), 0DT, false, Voucher);
        LibraryTimeZone.ClearSessionEntraAppTimeZone();
    end;

    local procedure AssertDefaultStartIsSessionMidnight(Voucher: Record "NPR NpRv Voucher"; SessionMidnightBefore: DateTime; SessionMidnightAfter: DateTime; RowId: Text)
    var
        DefaultStartAtSessionMidnightLbl: Label '%1: default start at 00:00 of the session date', Locked = true, Comment = '%1 = row id';
    begin
        AssertMomentIsOneOf(Voucher."Starting Date", SessionMidnightBefore, SessionMidnightAfter, StrSubstNo(DefaultStartAtSessionMidnightLbl, RowId));
    end;

    local procedure AssertMomentIsOneOf(Actual: DateTime; ExpectedBefore: DateTime; ExpectedAfter: DateTime; Expectation: Text)
    var
        Assert: Codeunit Assert;
    begin
        if Format(Actual, 0, 9) = Format(ExpectedAfter, 0, 9) then
            exit;
        Assert.AreEqual(Format(ExpectedBefore, 0, 9), Format(Actual, 0, 9), Expectation);
    end;

    local procedure AssertMomentBetween(Actual: DateTime; ExpectedFrom: DateTime; ExpectedTo: DateTime; Expectation: Text)
    var
        Assert: Codeunit Assert;
        MomentOutOfRangeLbl: Label '%1: expected from %2 to %3, actual %4', Locked = true, Comment = '%1 = expectation, %2 = earliest expected moment, %3 = latest expected moment, %4 = actual moment';
    begin
        // SQL Server stores a DateTime in steps of .000, .003 and .007 s, up to 2 ms off.
        ExpectedFrom -= 3;
        ExpectedTo += 3;
        Assert.IsTrue(
            (Actual >= ExpectedFrom) and (Actual <= ExpectedTo),
            StrSubstNo(MomentOutOfRangeLbl, Expectation, Format(ExpectedFrom, 0, 9), Format(ExpectedTo, 0, 9), Format(Actual, 0, 9)));
    end;

    local procedure PickZoneWhoseDateDiffersFromUtc(NowUtc: DateTime): Text[180]
    var
        UtcHour: Integer;
    begin
        Evaluate(UtcHour, CopyStr(Format(NowUtc, 0, 9), 12, 2));
        if UtcHour >= 10 then
            exit('Line Islands Standard Time');
        exit('Dateline Standard Time');
    end;

    local procedure TopUpOnOneDate(Voucher: Record "NPR NpRv Voucher"; ValidPeriod: DateFormula; TimeZoneId: Text[180]; var NowBefore: DateTime; var NowAfter: DateTime)
    var
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        Attempt: Integer;
    begin
        // A month-end clamp or a daylight saving change, now or at the end, can move the expected end back between the clock reads.
        for Attempt := 1 to 2 do begin
            Voucher.Get(Voucher."No.");
            NowBefore := CurrentDateTime();
            NpRvVoucherMgt.ExtendVoucherEndingDate(Today(), Voucher);
            NowAfter := CurrentDateTime();
            if ExpectedTopUpEnd(ValidPeriod, NowAfter, TimeZoneId) - ExpectedTopUpEnd(ValidPeriod, NowBefore, TimeZoneId) = NowAfter - NowBefore then
                exit;
        end;
    end;

    local procedure ExpectedTopUpEnd(ValidPeriod: DateFormula; NowUtc: DateTime; TimeZoneId: Text[180]): DateTime
    begin
        if TimeZoneId = '' then
            exit(CreateDateTime(CalcDate(ValidPeriod, DT2Date(NowUtc)), DT2Time(NowUtc)));
        exit(ZoneLocalEnd(ValidPeriod, NowUtc, TimeZoneId));
    end;

    local procedure StartOfZoneDay(NowUtc: DateTime; TimeZoneId: Text[180]): DateTime
    var
        TimeZone: Codeunit "Time Zone";
    begin
        exit(LocalWallClockToUtc(UtcMomentOf(UtcDatePart(NowUtc + TimeZone.GetTimezoneOffset(NowUtc, TimeZoneId)), 000000T), TimeZoneId));
    end;

    local procedure ZoneDate(NowUtc: DateTime; TimeZoneId: Text[180]): Date
    var
        TimeZone: Codeunit "Time Zone";
    begin
        exit(UtcDatePart(NowUtc + TimeZone.GetTimezoneOffset(NowUtc, TimeZoneId)));
    end;

    local procedure ZoneLocalEnd(ValidPeriod: DateFormula; NowUtc: DateTime; TimeZoneId: Text[180]): DateTime
    var
        TimeZone: Codeunit "Time Zone";
        LocalWallClock: DateTime;
    begin
        LocalWallClock := NowUtc + TimeZone.GetTimezoneOffset(NowUtc, TimeZoneId);
        exit(LocalWallClockToUtc(UtcMomentOf(CalcDate(ValidPeriod, UtcDatePart(LocalWallClock)), UtcTimePart(LocalWallClock)), TimeZoneId));
    end;

    local procedure LocalWallClockToUtc(LocalWallClock: DateTime; TimeZoneId: Text[180]): DateTime
    var
        TimeZone: Codeunit "Time Zone";
        OffsetBefore: Duration;
        OffsetAfter: Duration;
        OneDay: Duration;
    begin
        // A repeated local time takes its first occurrence; a skipped local time keeps the offset from before the change.
        OneDay := 24 * 60 * 60 * 1000;
        OffsetBefore := TimeZone.GetTimezoneOffset(LocalWallClock - OneDay, TimeZoneId);
        if TimeZone.GetTimezoneOffset(LocalWallClock - OffsetBefore, TimeZoneId) = OffsetBefore then
            exit(LocalWallClock - OffsetBefore);
        OffsetAfter := TimeZone.GetTimezoneOffset(LocalWallClock + OneDay, TimeZoneId);
        if TimeZone.GetTimezoneOffset(LocalWallClock - OffsetAfter, TimeZoneId) = OffsetAfter then
            exit(LocalWallClock - OffsetAfter);
        exit(LocalWallClock - OffsetBefore);
    end;

    local procedure UtcDatePart(SourceDateTime: DateTime) UtcDate: Date
    begin
        Evaluate(UtcDate, CopyStr(Format(SourceDateTime, 0, 9), 1, 10), 9);
    end;

    local procedure UtcTimePart(SourceDateTime: DateTime) UtcTime: Time
    begin
        Evaluate(UtcTime, CopyStr(DelChr(Format(SourceDateTime, 0, 9), '>', 'Z'), 12), 9);
    end;

    local procedure UtcMomentOf(UtcDate: Date; UtcTime: Time) Result: DateTime
    begin
        Evaluate(Result, Format(UtcDate, 0, 9) + 'T' + Format(UtcTime, 0, 9) + 'Z', 9);
    end;

    local procedure UtcMoment(IsoText: Text) Result: DateTime
    begin
        Evaluate(Result, IsoText, 9);
    end;

    local procedure RomanceTimeZoneId(): Text[180]
    begin
        exit('Romance Standard Time');
    end;

    local procedure NewVoucherNo(): Code[20]
    var
        Voucher: Record "NPR NpRv Voucher";
        LibraryUtility: Codeunit "Library - Utility";
    begin
        exit(LibraryUtility.GenerateRandomCode20(Voucher.FieldNo("No."), Database::"NPR NpRv Voucher"));
    end;

    local procedure NewReferenceNo(): Text[50]
    begin
        exit(CopyStr(DelChr(Format(CreateGuid()), '=', '{}-'), 1, 20));
    end;

    #endregion
}