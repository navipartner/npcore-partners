codeunit 85681 "NPR SE CC Fiscal Print Tests"
{
    // [FEATURE] SKVFS 2014:9 7 kap. 2-3 §§: the X and Z reports print grand total försäljning, retur and netto for the reporting registreringsenhet (COM-1975)
    Subtype = Test;

    var
        _POSStore: Record "NPR POS Store";
        _Assert: Codeunit Assert;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportGrandTotalsCoverOnlyItsOwnUnit()
    var
        OtherUnit: Record "NPR POS Unit";
        POSUnit: Record "NPR POS Unit";
        ZReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] Another register's checkpoints do not leak into the grand totals of the reported register
        Initialize();

        // [GIVEN] A Z report and an X report on another unit, taken before a Z report on the reported unit
        CreatePOSUnit(POSUnit);
        CreatePOSUnit(OtherUnit);
        CreateZReport(OtherUnit, 5000, -700, 5000, -700);
        CreateXReport(OtherUnit, 300, -30);
        ZReport := CreateZReport(POSUnit, 1000, -100, 1000, -100);

        // [WHEN] The Z report is printed
        PrintJob := PrintReport(ZReport);

        // [THEN] Only the reported unit's accumulated sales and returns are on the paper
        AssertGrandTotalsPrinted(PrintJob, 1000, 100);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportGrandTotalsAccumulateTheEarlierZReports()
    var
        POSUnit: Record "NPR POS Unit";
        SecondZReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] A Z report's grand totals are its own day plus every earlier day of the unit
        Initialize();

        // [GIVEN] Two Z reports on the same unit
        CreatePOSUnit(POSUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        SecondZReport := CreateZReport(POSUnit, 400, -40, 1400, -140);

        // [WHEN] The second Z report is printed
        PrintJob := PrintReport(SecondZReport);

        // [THEN] Both days are in the grand totals
        AssertGrandTotalsPrinted(PrintJob, 1400, 140);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReprintedZReportKeepsTheGrandTotalsOfItsClosingTime()
    var
        POSUnit: Record "NPR POS Unit";
        SecondZReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] Reprinting an old Z report shows the grand totals it had when it was taken, not those of later days
        Initialize();

        // [GIVEN] Three Z reports on the same unit
        CreatePOSUnit(POSUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        SecondZReport := CreateZReport(POSUnit, 400, -40, 1400, -140);
        CreateZReport(POSUnit, 600, -60, 2000, -200);

        // [WHEN] The second Z report is reprinted
        PrintJob := PrintReport(SecondZReport);

        // [THEN] The third day is not in its grand totals
        AssertGrandTotalsPrinted(PrintJob, 1400, 140);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZReportWithNothingToBalanceKeepsTheEarlierGrandTotals()
    var
        POSUnit: Record "NPR POS Unit";
        EmptyZReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] A Z report closed with nothing to balance stores no running totals, yet its grand totals must not drop to zero
        Initialize();

        // [GIVEN] A Z report, then a Z report on a day without sales that was closed without storing running totals
        CreatePOSUnit(POSUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        EmptyZReport := CreateZReport(POSUnit, 0, 0, 0, 0);

        // [WHEN] The empty Z report is printed
        PrintJob := PrintReport(EmptyZReport);

        // [THEN] The earlier day is still in the grand totals
        AssertGrandTotalsPrinted(PrintJob, 1000, 100);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure XReportAfterAZReportWithNothingToBalanceKeepsTheEarlierGrandTotals()
    var
        POSUnit: Record "NPR POS Unit";
        XReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] An X report taken after a Z report that stored no running totals still carries the unit's history
        Initialize();

        // [GIVEN] A Z report, a Z report closed without storing running totals, and an X report
        CreatePOSUnit(POSUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        CreateZReport(POSUnit, 0, 0, 0, 0);
        XReport := CreateXReport(POSUnit, 200, -20);

        // [WHEN] The X report is printed
        PrintJob := PrintReport(XReport);

        // [THEN] The earlier day and the X report's own figures are in the grand totals
        AssertGrandTotalsPrinted(PrintJob, 1200, 120);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure XReportAddsItsOwnFiguresToTheClosedZReportsBeforeIt()
    var
        POSUnit: Record "NPR POS Unit";
        XReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] An X report covers the sales since the last Z report, so its grand totals are every closed Z report before it plus its own figures
        Initialize();

        // [GIVEN] Two closed Z reports, a Z report that is still open, an X report and a later Z report on the same unit
        CreatePOSUnit(POSUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        CreateZReport(POSUnit, 400, -40, 1400, -140);
        CreateOpenZReport(POSUnit, 50, -5);
        XReport := CreateXReport(POSUnit, 200, -20);
        CreateZReport(POSUnit, 600, -60, 2000, -200);

        // [WHEN] The X report is printed
        PrintJob := PrintReport(XReport);

        // [THEN] The grand totals are the two closed days plus the X report's own sales and returns
        AssertGrandTotalsPrinted(PrintJob, 1600, 160);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure XReportOnANewUnitPrintsItsOwnFiguresAsGrandTotals()
    var
        POSUnit: Record "NPR POS Unit";
        OtherUnit: Record "NPR POS Unit";
        XReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] Before a unit's first Z report, its grand totals are the X report's own figures
        Initialize();

        // [GIVEN] An X report on a unit without Z reports, and a Z report on another unit
        CreatePOSUnit(POSUnit);
        CreatePOSUnit(OtherUnit);
        CreateZReport(OtherUnit, 5000, -700, 5000, -700);
        XReport := CreateXReport(POSUnit, 200, -20);

        // [WHEN] The X report is printed
        PrintJob := PrintReport(XReport);

        // [THEN] Its own sales and returns are the grand totals
        AssertGrandTotalsPrinted(PrintJob, 200, 20);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure XReportIgnoresClosedCheckpointsThatAreNotZReports()
    var
        MasterUnit: Record "NPR POS Unit";
        POSUnit: Record "NPR POS Unit";
        MasterZReport: Record "NPR POS Workshift Checkpoint";
        WorkshiftClose: Record "NPR POS Workshift Checkpoint";
        XReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] A closed work shift checkpoint is consolidated into another unit's Z report, so it is not a day of its own in the grand totals
        Initialize();

        // [GIVEN] A Z report on the unit, a closed work shift checkpoint on it consolidated into a master unit's Z report, and an X report
        CreatePOSUnit(POSUnit);
        CreatePOSUnit(MasterUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        MasterZReport := CreateZReport(MasterUnit, 300, -30, 300, -30);
        InitCheckpoint(WorkshiftClose, POSUnit, 300, -30, 0, 0);
        WorkshiftClose.Type := WorkshiftClose.Type::WORKSHIFT_CLOSE;
        WorkshiftClose."Consolidated With Entry No." := MasterZReport."Entry No.";
        WorkshiftClose.Insert();
        XReport := CreateXReport(POSUnit, 200, -20);

        // [WHEN] The X report is printed
        PrintJob := PrintReport(XReport);

        // [THEN] Only the Z report and the X report's own figures are in the grand totals
        AssertGrandTotalsPrinted(PrintJob, 1200, 120);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GrandTotalReturIsTheAbsoluteValueOfAllReturnsTogether()
    var
        POSUnit: Record "NPR POS Unit";
        XReport: Record "NPR POS Workshift Checkpoint";
        PrintJob: Text;
    begin
        // [SCENARIO] SKVFS 2014:9 2 kap. 6 §: grand total retur is the absolute value of the accumulated returns, so returns of opposite sign offset each other first
        Initialize();

        // [GIVEN] A Z report with returns of -100 and an X report whose returns add up to +30, as when a negative priced item is taken back
        CreatePOSUnit(POSUnit);
        CreateZReport(POSUnit, 1000, -100, 1000, -100);
        XReport := CreateXReport(POSUnit, 200, 30);

        // [WHEN] The X report is printed
        PrintJob := PrintReport(XReport);

        // [THEN] Grand total retur is |-100 + 30| = 70, not 100 + 30
        AssertGrandTotalsPrinted(PrintJob, 1200, 70);
    end;

    local procedure Initialize()
    var
        SEFiscalizationSetup: Record "NPR SE Fiscalization Setup.";
    begin
        if not SEFiscalizationSetup.Get() then begin
            SEFiscalizationSetup.Init();
            SEFiscalizationSetup.Insert();
        end;
        SEFiscalizationSetup."Enable SE Fiscal" := true;
        SEFiscalizationSetup.Modify();

        _POSStore.Init();
        _POSStore.Code := NewCode();
        _POSStore.Name := 'Test Store';
        _POSStore.Address := 'Storgatan 1';
        _POSStore.City := 'Stockholm';
        _POSStore.Insert();
    end;

    local procedure CreatePOSUnit(var POSUnit: Record "NPR POS Unit")
    begin
        POSUnit.Init();
        POSUnit."No." := NewCode();
        POSUnit."POS Store Code" := _POSStore.Code;
        POSUnit.Insert();
    end;

    local procedure CreateZReport(POSUnit: Record "NPR POS Unit"; SalesAmount: Decimal; ReturnAmount: Decimal; PerpetualSalesAmount: Decimal; PerpetualReturnAmount: Decimal) POSWorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint"
    begin
        InitCheckpoint(POSWorkshiftCheckpoint, POSUnit, SalesAmount, ReturnAmount, PerpetualSalesAmount, PerpetualReturnAmount);
        POSWorkshiftCheckpoint.Type := POSWorkshiftCheckpoint.Type::ZREPORT;
        POSWorkshiftCheckpoint.Insert();
    end;

    local procedure CreateOpenZReport(POSUnit: Record "NPR POS Unit"; SalesAmount: Decimal; ReturnAmount: Decimal) POSWorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint"
    begin
        InitCheckpoint(POSWorkshiftCheckpoint, POSUnit, SalesAmount, ReturnAmount, 0, 0);
        POSWorkshiftCheckpoint.Type := POSWorkshiftCheckpoint.Type::ZREPORT;
        POSWorkshiftCheckpoint.Open := true;
        POSWorkshiftCheckpoint.Insert();
    end;

    local procedure CreateXReport(POSUnit: Record "NPR POS Unit"; SalesAmount: Decimal; ReturnAmount: Decimal) POSWorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint"
    begin
        InitCheckpoint(POSWorkshiftCheckpoint, POSUnit, SalesAmount, ReturnAmount, 0, 0);
        POSWorkshiftCheckpoint.Type := POSWorkshiftCheckpoint.Type::XREPORT;
        POSWorkshiftCheckpoint.Open := true;
        POSWorkshiftCheckpoint.Insert();
    end;

    local procedure InitCheckpoint(var POSWorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint"; POSUnit: Record "NPR POS Unit"; SalesAmount: Decimal; ReturnAmount: Decimal; PerpetualSalesAmount: Decimal; PerpetualReturnAmount: Decimal)
    begin
        POSWorkshiftCheckpoint.Init();
        POSWorkshiftCheckpoint."POS Unit No." := POSUnit."No.";
        POSWorkshiftCheckpoint."Direct Item Sales (LCY)" := SalesAmount;
        POSWorkshiftCheckpoint."Direct Item Returns (LCY)" := ReturnAmount;
        POSWorkshiftCheckpoint."Perpetual Dir. Item Sales(LCY)" := PerpetualSalesAmount;
        POSWorkshiftCheckpoint."Perpetual Dir. Item Ret. (LCY)" := PerpetualReturnAmount;
    end;

    local procedure PrintReport(POSWorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint"): Text
    var
        Base64Convert: Codeunit "Base64 Convert";
        RetailPrintHandler: Codeunit "NPR Retail Print Handler";
    begin
        BindSubscription(RetailPrintHandler);
        Codeunit.Run(Codeunit::"NPR SE CleanCash Fiscal Print", POSWorkshiftCheckpoint);
        UnbindSubscription(RetailPrintHandler);
        exit(Base64Convert.FromBase64(RetailPrintHandler.GetPrintJobBase64(), TextEncoding::Windows, 1252));
    end;

    local procedure AssertGrandTotalsPrinted(PrintJob: Text; Sales: Decimal; Returns: Decimal)
    begin
        AssertLinePrinted(PrintJob, 'Grand total försäljning', Sales);
        AssertLinePrinted(PrintJob, 'Grand total retur', Returns);
        AssertLinePrinted(PrintJob, 'Grand total netto', Sales - Returns);
    end;

    local procedure AssertLinePrinted(PrintJob: Text; Caption: Text; Amount: Decimal)
    var
        AmountText: Text;
        ExpectedLine: Text;
    begin
        AmountText := Format(Amount, 0, '<SIGN><INTEGER><DECIMALS,3>');
        ExpectedLine := PadStr(Caption, 42 - StrLen(AmountText), ' ') + AmountText;
        _Assert.IsTrue(StrPos(PrintJob, ExpectedLine) > 0, StrSubstNo('The report must print the line ''%1''. End of the printout: %2', ExpectedLine, ReadableEnd(PrintJob)));
    end;

    local procedure ReadableEnd(PrintJob: Text) Result: Text
    var
        Character: Char;
        Index: Integer;
        StartIndex: Integer;
    begin
        // The grand totals are the last lines of the printout. ESC/POS control bytes would end the failure message early, so they are shown as '|'
        StartIndex := StrLen(PrintJob) - 250;
        if StartIndex < 1 then
            StartIndex := 1;
        for Index := StartIndex to StrLen(PrintJob) do begin
            Character := PrintJob[Index];
            if Character < 32 then
                Result += '|'
            else
                Result += Format(Character);
        end;
    end;

    local procedure NewCode(): Code[10]
    begin
        exit(CopyStr(DelChr(Format(CreateGuid()), '=', '{}-'), 1, 10));
    end;
}
