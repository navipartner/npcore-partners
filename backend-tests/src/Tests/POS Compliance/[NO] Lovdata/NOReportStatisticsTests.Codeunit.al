codeunit 85716 "NPR NO Report Statistics Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _EFTEURMethodTok: Label 'T1943EFTEU', Locked = true;
        _CashEURMethodTok: Label 'T1943EUR', Locked = true;
        _CashNOKMethodTok: Label 'T1943NOK', Locked = true;
        _EURTok: Label 'EUR', Locked = true;
        _POSUnitTok: Label 'T1943', Locked = true;
        _ForeignCurrencyTok: Label 'T1943C', Locked = true;
        _NOKBinTok: Label 'T1943BNOK', Locked = true;
        _EURBinTok: Label 'T1943BEUR', Locked = true;
        _EFTBinTok: Label 'T1943BEFT', Locked = true;
        _SafeBinTok: Label 'T1943BSAFE', Locked = true;
        _WorkshiftEntryNo: Integer;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CardTotalsAreInLocalCurrency()
    var
        POSEntry: Record "NPR POS Entry";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
        AmountCards: Decimal;
        CountCards: Integer;
    begin
        // [SCENARIO] A card payment in EUR is reported in the card totals with its NOK value, not its EUR amount.

        // [GIVEN] A sale paid by card with EUR 10 posted as NOK 120
        CreatePaymentMethods();
        CreatePOSEntry(POSEntry);
        CreatePaymentLine(POSEntry, _EFTEURMethodTok, _EURTok, 10, 120);
        CreateSuccessfulEFTRequest(POSEntry);

        // [WHEN] The card totals are calculated
        POSEntry.SetRange("Entry No.", POSEntry."Entry No.");
        NOReportStatisticsMgt.CalcCardsAmountAndQuantity(POSEntry, AmountCards, CountCards);

        // [THEN] The card total is NOK 120 from one sale
        _Assert.AreEqual(120, AmountCards, 'The card total must be the NOK amount of the EUR card payment.');
        _Assert.AreEqual(1, CountCards, 'One card sale must be counted.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OtherPaymentTotalsAreInLocalCurrency()
    var
        POSEntry: Record "NPR POS Entry";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
        AmountOther: Decimal;
        CountOther: Integer;
    begin
        // [SCENARIO] A sale paid partly in EUR cash and partly in NOK cash is reported in the other-payment totals in NOK.

        // [GIVEN] A sale paid with EUR 10 (NOK 120) and NOK 50 in cash
        CreatePaymentMethods();
        CreatePOSEntry(POSEntry);
        CreatePaymentLine(POSEntry, _CashEURMethodTok, _EURTok, 10, 120);
        CreatePaymentLine(POSEntry, _CashNOKMethodTok, '', 50, 50);

        // [WHEN] The other-payment totals are calculated
        POSEntry.SetRange("Entry No.", POSEntry."Entry No.");
        NOReportStatisticsMgt.CalcOtherPaymentsAmountAndQuantity(POSEntry, AmountOther, CountOther);

        // [THEN] The other-payment total is NOK 170 from one sale
        _Assert.AreEqual(170, AmountOther, 'The other-payment total must be the sum of the NOK amounts.');
        _Assert.AreEqual(1, CountOther, 'One sale with other payments must be counted.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OtherPaymentSaleWithChangeInNOKIsCounted()
    var
        POSEntry: Record "NPR POS Entry";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
        AmountOther: Decimal;
        CountOther: Integer;
    begin
        // [SCENARIO] A sale paid in EUR cash with change given back in NOK is counted with its net NOK amount.

        // [GIVEN] A sale paid with EUR 10 (NOK 120) and NOK 20 given back as change
        CreatePaymentMethods();
        CreatePOSEntry(POSEntry);
        CreatePaymentLine(POSEntry, _CashEURMethodTok, _EURTok, 10, 120);
        CreatePaymentLine(POSEntry, _CashNOKMethodTok, '', -20, -20);

        // [WHEN] The other-payment totals are calculated
        POSEntry.SetRange("Entry No.", POSEntry."Entry No.");
        NOReportStatisticsMgt.CalcOtherPaymentsAmountAndQuantity(POSEntry, AmountOther, CountOther);

        // [THEN] The other-payment total is NOK 100 from one sale
        _Assert.AreEqual(100, AmountOther, 'The other-payment total must be the net NOK amount of the sale.');
        _Assert.AreEqual(1, CountOther, 'The sale must be counted.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OtherPaymentTotalsStartFromZero()
    var
        POSEntry: Record "NPR POS Entry";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
        AmountOther: Decimal;
        CountOther: Integer;
    begin
        // [SCENARIO] The other-payment totals of one salesperson do not carry over the totals of the salesperson calculated before.

        // [GIVEN] Totals left over from an earlier calculation and a sale paid with NOK 50 in cash
        AmountOther := 999;
        CountOther := 9;
        CreatePaymentMethods();
        CreatePOSEntry(POSEntry);
        CreatePaymentLine(POSEntry, _CashNOKMethodTok, '', 50, 50);

        // [WHEN] The other-payment totals are calculated
        POSEntry.SetRange("Entry No.", POSEntry."Entry No.");
        NOReportStatisticsMgt.CalcOtherPaymentsAmountAndQuantity(POSEntry, AmountOther, CountOther);

        // [THEN] Only the new sale is in the totals
        _Assert.AreEqual(50, AmountOther, 'The other-payment total must not include amounts from an earlier calculation.');
        _Assert.AreEqual(1, CountOther, 'The other-payment count must not include sales from an earlier calculation.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PaymentMethodTotalsAreInLocalCurrency()
    var
        POSEntry: Record "NPR POS Entry";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
        Amount: Decimal;
        FirstEntryNo: Integer;
        Quantity: Integer;
    begin
        // [SCENARIO] The per payment method lines of the X/Z report show a EUR payment method in NOK, like the card and other-payment totals.

        // [GIVEN] Totals left over from an earlier payment method
        // [GIVEN] Two sales paid with EUR cash: EUR 10 (NOK 120) and EUR 5 (NOK 60), the second also with NOK 40 in cash
        Amount := 999;
        Quantity := 9;
        CreatePaymentMethods();
        CreatePOSEntry(POSEntry);
        CreatePaymentLine(POSEntry, _CashEURMethodTok, _EURTok, 10, 120);
        FirstEntryNo := POSEntry."Entry No.";
        CreatePOSEntry(POSEntry);
        CreatePaymentLine(POSEntry, _CashEURMethodTok, _EURTok, 5, 60);
        CreatePaymentLine(POSEntry, _CashNOKMethodTok, '', 40, 40);

        // [WHEN] The EUR payment method total is calculated
        POSEntry.SetRange("Entry No.", FirstEntryNo, POSEntry."Entry No.");
        NOReportStatisticsMgt.CalcPaymentMethodAmountAndQuantity(POSEntry, _CashEURMethodTok, Amount, Quantity);

        // [THEN] The total is NOK 180 from two sales
        _Assert.AreEqual(180, Amount, 'The payment method total must be the sum of the NOK amounts.');
        _Assert.AreEqual(2, Quantity, 'Two sales with the payment method must be counted.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PaymentMethodsAreListedOncePerMethod()
    var
        TempEFTPaymentMethod: Record "NPR POS Payment Method" temporary;
        TempOtherPaymentMethod: Record "NPR POS Payment Method" temporary;
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
    begin
        // [SCENARIO] The X/Z report prints one line per payment method, even when the method is counted in several bins.

        // [GIVEN] A workshift checkpoint where EUR cash is counted in two bins, NOK cash in one bin and the EUR card in one bin
        CreatePaymentMethods();
        InitWorkshiftCheckpoint();
        CreateBinCheckpoint(_CashEURMethodTok, _EURBinTok, '', 0, 0D);
        CreateBinCheckpoint(_CashEURMethodTok, _SafeBinTok, '', 0, 0D);
        CreateBinCheckpoint(_CashNOKMethodTok, _NOKBinTok, '', 0, 0D);
        CreateBinCheckpoint(_EFTEURMethodTok, _EFTBinTok, '', 0, 0D);

        // [WHEN] The payment methods of the checkpoint are listed for the card part and for the other-payment part
        NOReportStatisticsMgt.GetPaymentMethodsInCheckpoint(_WorkshiftEntryNo, true, TempEFTPaymentMethod);
        NOReportStatisticsMgt.GetPaymentMethodsInCheckpoint(_WorkshiftEntryNo, false, TempOtherPaymentMethod);

        // [THEN] The card part has the EUR card once and the other-payment part has EUR cash and NOK cash once each
        _Assert.RecordCount(TempEFTPaymentMethod, 1);
        _Assert.IsTrue(TempEFTPaymentMethod.Get(_EFTEURMethodTok), 'The card payment method must be listed in the card part.');
        _Assert.RecordCount(TempOtherPaymentMethod, 2);
        _Assert.IsTrue(TempOtherPaymentMethod.Get(_CashEURMethodTok), 'The EUR cash payment method must be listed once.');
        _Assert.IsTrue(TempOtherPaymentMethod.Get(_CashNOKMethodTok), 'The NOK cash payment method must be listed once.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BankDepositIsInLocalCurrencyWithFixedRate()
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
    begin
        // [SCENARIO] A bank deposit from a EUR bin is added to the bank deposit total with its NOK value when the payment method uses a fixed rate.

        // [GIVEN] EUR cash with a fixed rate of 1200 NOK per 100 EUR
        CreatePaymentMethods();
        POSPaymentMethod.Get(_CashEURMethodTok);
        POSPaymentMethod."Currency Code" := _ForeignCurrencyTok;
        POSPaymentMethod."Use Stand. Exc. Rate for Bal." := false;
        POSPaymentMethod."Fixed Rate" := 1200;
        POSPaymentMethod.Modify();

        // [GIVEN] A workshift checkpoint with NOK 5000 deposited from the NOK bin and EUR 100 deposited from the EUR bin
        InitWorkshiftCheckpoint();
        CreateBinCheckpoint(_CashNOKMethodTok, _NOKBinTok, '', 5000, Today());
        CreateBinCheckpoint(_CashEURMethodTok, _EURBinTok, _ForeignCurrencyTok, 100, Today());

        // [WHEN] The bank deposit total is calculated
        // [THEN] The total is NOK 6200
        _Assert.AreEqual(6200, NOReportStatisticsMgt.GetBankDepositAmount(_WorkshiftEntryNo), 'The bank deposit total must be the sum of the NOK amounts.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BankDepositIsInLocalCurrencyWithExchangeRate()
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
    begin
        // [SCENARIO] A bank deposit from a EUR bin is added to the bank deposit total with its NOK value when the payment method uses the standard exchange rate.

        // [GIVEN] EUR cash using the standard exchange rate of 12 NOK per EUR
        CreatePaymentMethods();
        CreateCurrencyWithExchangeRate(12, 0.01);
        POSPaymentMethod.Get(_CashEURMethodTok);
        POSPaymentMethod."Currency Code" := _ForeignCurrencyTok;
        POSPaymentMethod."Use Stand. Exc. Rate for Bal." := true;
        POSPaymentMethod.Modify();

        // [GIVEN] A workshift checkpoint with NOK 5000 deposited from the NOK bin and EUR 100 deposited from the EUR bin
        InitWorkshiftCheckpoint();
        CreateBinCheckpoint(_CashNOKMethodTok, _NOKBinTok, '', 5000, Today());
        CreateBinCheckpoint(_CashEURMethodTok, _EURBinTok, _ForeignCurrencyTok, 100, Today());

        // [WHEN] The bank deposit total is calculated
        // [THEN] The total is NOK 6200
        _Assert.AreEqual(6200, NOReportStatisticsMgt.GetBankDepositAmount(_WorkshiftEntryNo), 'The bank deposit total must be the sum of the NOK amounts.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BankDepositIsRoundedToLocalCurrencyCents()
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
    begin
        // [SCENARIO] The NOK value of a foreign-currency bank deposit is rounded to NOK cents, not with the rounding precision of the foreign currency.

        // [GIVEN] A foreign currency rounded to whole units with a standard exchange rate of 12 NOK per unit
        CreatePaymentMethods();
        CreateCurrencyWithExchangeRate(12, 1);
        POSPaymentMethod.Get(_CashEURMethodTok);
        POSPaymentMethod."Currency Code" := _ForeignCurrencyTok;
        POSPaymentMethod."Use Stand. Exc. Rate for Bal." := true;
        POSPaymentMethod.Modify();

        // [GIVEN] A workshift checkpoint with NOK 5000 deposited from the NOK bin and 10.01 deposited from the foreign-currency bin
        InitWorkshiftCheckpoint();
        CreateBinCheckpoint(_CashNOKMethodTok, _NOKBinTok, '', 5000, Today());
        CreateBinCheckpoint(_CashEURMethodTok, _EURBinTok, _ForeignCurrencyTok, 10.01, Today());

        // [WHEN] The bank deposit total is calculated
        // [THEN] The total is NOK 5120.12
        _Assert.AreEqual(5120.12, NOReportStatisticsMgt.GetBankDepositAmount(_WorkshiftEntryNo), 'The NOK value of the deposit must be rounded to NOK cents.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BankDepositWithFixedRateIsRoundedToLocalCurrencyCents()
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
    begin
        // [SCENARIO] The NOK value of a fixed-rate bank deposit is rounded to NOK cents, not with the cash rounding of the payment method.

        // [GIVEN] Foreign-currency cash with a fixed rate of 1200 NOK per 100 units and cash rounding to whole units
        CreatePaymentMethods();
        POSPaymentMethod.Get(_CashEURMethodTok);
        POSPaymentMethod."Currency Code" := _ForeignCurrencyTok;
        POSPaymentMethod."Use Stand. Exc. Rate for Bal." := false;
        POSPaymentMethod."Fixed Rate" := 1200;
        POSPaymentMethod."Rounding Precision" := 1;
        POSPaymentMethod.Modify();

        // [GIVEN] A workshift checkpoint with NOK 5000 deposited from the NOK bin and 10.01 deposited from the foreign-currency bin
        InitWorkshiftCheckpoint();
        CreateBinCheckpoint(_CashNOKMethodTok, _NOKBinTok, '', 5000, Today());
        CreateBinCheckpoint(_CashEURMethodTok, _EURBinTok, _ForeignCurrencyTok, 10.01, Today());

        // [WHEN] The bank deposit total is calculated
        // [THEN] The total is NOK 5120.12
        _Assert.AreEqual(5120.12, NOReportStatisticsMgt.GetBankDepositAmount(_WorkshiftEntryNo), 'The NOK value of the deposit must be rounded to NOK cents.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BankDepositIsConvertedWhenPaymentTypeIsBlank()
    var
        PaymentBinCheckpoint: Record "NPR POS Payment Bin Checkp.";
        POSPaymentMethod: Record "NPR POS Payment Method";
        NOReportStatisticsMgt: Codeunit "NPR NO Report Statistics Mgt.";
    begin
        // [SCENARIO] A foreign-currency bank deposit is converted with the payment method of the bin even when the end of day counting left the payment type blank.

        // [GIVEN] Foreign-currency cash with a fixed rate of 1200 NOK per 100 units
        CreatePaymentMethods();
        POSPaymentMethod.Get(_CashEURMethodTok);
        POSPaymentMethod."Currency Code" := _ForeignCurrencyTok;
        POSPaymentMethod."Use Stand. Exc. Rate for Bal." := false;
        POSPaymentMethod."Fixed Rate" := 1200;
        POSPaymentMethod.Modify();

        // [GIVEN] A workshift checkpoint with NOK 5000 and 100 foreign-currency units deposited, the foreign-currency bin without a payment type
        InitWorkshiftCheckpoint();
        CreateBinCheckpoint(_CashNOKMethodTok, _NOKBinTok, '', 5000, Today());
        CreateBinCheckpoint(_CashEURMethodTok, _EURBinTok, _ForeignCurrencyTok, 100, Today());
        PaymentBinCheckpoint.SetRange("Workshift Checkpoint Entry No.", _WorkshiftEntryNo);
        PaymentBinCheckpoint.SetRange("Payment Bin No.", _EURBinTok);
        PaymentBinCheckpoint.ModifyAll("Payment Type No.", '');

        // [WHEN] The bank deposit total is calculated
        // [THEN] The total is NOK 6200
        _Assert.AreEqual(6200, NOReportStatisticsMgt.GetBankDepositAmount(_WorkshiftEntryNo), 'The deposit must be converted with the payment method of the bin.');
    end;

    local procedure CreatePaymentMethods()
    begin
        CreatePaymentMethod(_EFTEURMethodTok, Enum::"NPR Payment Processing Type"::EFT, _EURTok);
        CreatePaymentMethod(_CashEURMethodTok, Enum::"NPR Payment Processing Type"::CASH, _EURTok);
        CreatePaymentMethod(_CashNOKMethodTok, Enum::"NPR Payment Processing Type"::CASH, '');
    end;

    local procedure CreatePaymentMethod(MethodCode: Code[10]; ProcessingType: Enum "NPR Payment Processing Type"; CurrencyCode: Code[10])
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
    begin
        if POSPaymentMethod.Get(MethodCode) then
            POSPaymentMethod.Delete();
        POSPaymentMethod.Init();
        POSPaymentMethod.Code := MethodCode;
        POSPaymentMethod."Processing Type" := ProcessingType;
        POSPaymentMethod."Currency Code" := CurrencyCode;
        POSPaymentMethod.Insert();
    end;

    local procedure InitWorkshiftCheckpoint()
    var
        PaymentBinCheckpoint: Record "NPR POS Payment Bin Checkp.";
    begin
        _WorkshiftEntryNo := 194301;
        PaymentBinCheckpoint.SetRange("Workshift Checkpoint Entry No.", _WorkshiftEntryNo);
        PaymentBinCheckpoint.DeleteAll();
    end;

    local procedure CreateBinCheckpoint(MethodCode: Code[10]; BinCode: Code[10]; CurrencyCode: Code[10]; BankDepositAmount: Decimal; CheckpointDate: Date)
    var
        PaymentBinCheckpoint: Record "NPR POS Payment Bin Checkp.";
    begin
        PaymentBinCheckpoint.Init();
        PaymentBinCheckpoint."Entry No." := 0;
        PaymentBinCheckpoint."Workshift Checkpoint Entry No." := _WorkshiftEntryNo;
        PaymentBinCheckpoint."Payment Method No." := MethodCode;
        PaymentBinCheckpoint."Payment Type No." := MethodCode;
        PaymentBinCheckpoint."Payment Bin No." := BinCode;
        PaymentBinCheckpoint."Currency Code" := CurrencyCode;
        PaymentBinCheckpoint."Include In Counting" := PaymentBinCheckpoint."Include In Counting"::YES;
        PaymentBinCheckpoint."Bank Deposit Amount" := BankDepositAmount;
        PaymentBinCheckpoint."Checkpoint Date" := CheckpointDate;
        PaymentBinCheckpoint.Insert();
    end;

    local procedure CreateCurrencyWithExchangeRate(LCYPerCurrencyUnit: Decimal; AmountRoundingPrecision: Decimal)
    var
        Currency: Record Currency;
        CurrencyExchangeRate: Record "Currency Exchange Rate";
    begin
        if not Currency.Get(_ForeignCurrencyTok) then begin
            Currency.Init();
            Currency.Code := _ForeignCurrencyTok;
            Currency.Insert();
        end;
        Currency."Amount Rounding Precision" := AmountRoundingPrecision;
        Currency.Modify();

        CurrencyExchangeRate.SetRange("Currency Code", _ForeignCurrencyTok);
        CurrencyExchangeRate.DeleteAll();
        CurrencyExchangeRate.Init();
        CurrencyExchangeRate."Currency Code" := _ForeignCurrencyTok;
        CurrencyExchangeRate."Starting Date" := CalcDate('<-1Y>', Today());
        CurrencyExchangeRate."Exchange Rate Amount" := 1;
        CurrencyExchangeRate."Adjustment Exch. Rate Amount" := 1;
        CurrencyExchangeRate."Relational Exch. Rate Amount" := LCYPerCurrencyUnit;
        CurrencyExchangeRate."Relational Adjmt Exch Rate Amt" := LCYPerCurrencyUnit;
        CurrencyExchangeRate.Insert();
    end;

    local procedure CreatePOSEntry(var POSEntry: Record "NPR POS Entry")
    begin
        POSEntry.Init();
        POSEntry."Entry No." := 0;
        POSEntry."POS Unit No." := _POSUnitTok;
        POSEntry."Entry Type" := POSEntry."Entry Type"::"Direct Sale";
        POSEntry.Insert();
        POSEntry."Document No." := CopyStr('T1943-' + Format(POSEntry."Entry No."), 1, MaxStrLen(POSEntry."Document No."));
        POSEntry.Modify();
    end;

    local procedure CreatePaymentLine(POSEntry: Record "NPR POS Entry"; MethodCode: Code[10]; CurrencyCode: Code[10]; Amount: Decimal; AmountLCY: Decimal)
    var
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        LineNo: Integer;
    begin
        POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        if POSEntryPaymentLine.FindLast() then
            LineNo := POSEntryPaymentLine."Line No.";
        POSEntryPaymentLine.Init();
        POSEntryPaymentLine."POS Entry No." := POSEntry."Entry No.";
        POSEntryPaymentLine."Line No." := LineNo + 10000;
        POSEntryPaymentLine."POS Unit No." := POSEntry."POS Unit No.";
        POSEntryPaymentLine."Document No." := POSEntry."Document No.";
        POSEntryPaymentLine."POS Payment Method Code" := MethodCode;
        POSEntryPaymentLine."Currency Code" := CurrencyCode;
        POSEntryPaymentLine.Amount := Amount;
        POSEntryPaymentLine."Payment Amount" := Amount;
        POSEntryPaymentLine."Amount (LCY)" := AmountLCY;
        POSEntryPaymentLine.Insert();
    end;

    local procedure CreateSuccessfulEFTRequest(POSEntry: Record "NPR POS Entry")
    var
        EFTTransactionRequest: Record "NPR EFT Transaction Request";
    begin
        EFTTransactionRequest.Init();
        EFTTransactionRequest."Entry No." := 0;
        EFTTransactionRequest."Sales Ticket No." := POSEntry."Document No.";
        EFTTransactionRequest."Register No." := POSEntry."POS Unit No.";
        EFTTransactionRequest.Successful := true;
        EFTTransactionRequest.Insert();
    end;
}
