codeunit 85663 "NPR Test Runner AL-Runner Off"
{
    Access = Internal;
    Subtype = TestRunner;
    TableNo = "Test Method Line";
    TestIsolation = Codeunit;
    Permissions = TableData "AL Test Suite" = rimd, TableData "Test Method Line" = rimd;

    var
        _ALTestSuite: Record "AL Test Suite";
        _CurrentTestMethodLine: Record "Test Method Line";
        _TestRunnerMgt: Codeunit "Test Runner - Mgt";

    trigger OnRun()
    var
        LibraryAlRunnerFeatures: Codeunit "NPR Library - AL Runner Feat.";
    begin
        LibraryAlRunnerFeatures.InitializeAllFeatures(false);
        _ALTestSuite.Get(Rec."Test Suite");
        _CurrentTestMethodLine.Copy(Rec);
        _TestRunnerMgt.RunTests(Rec);
    end;

    trigger OnBeforeTestRun(CodeunitID: Integer; CodeunitName: Text; FunctionName: Text; FunctionTestPermissions: TestPermissions): Boolean
    begin
        exit(
            _TestRunnerMgt.PlatformBeforeTestRun(
                CodeunitID, CopyStr(CodeunitName, 1, 30), CopyStr(FunctionName, 1, 128), FunctionTestPermissions, _ALTestSuite.Name, _CurrentTestMethodLine.GetFilter("Line No.")));
    end;

    trigger OnAfterTestRun(CodeunitID: Integer; CodeunitName: Text; FunctionName: Text; FunctionTestPermissions: TestPermissions; IsSuccess: Boolean)
    var
        SpfyRowVerFailSeam: Codeunit "NPR Spfy RowVer Fail Seam";
    begin
        SpfyRowVerFailSeam.Disarm();
        _TestRunnerMgt.PlatformAfterTestRun(
            CodeunitID, CopyStr(CodeunitName, 1, 30), CopyStr(FunctionName, 1, 128), FunctionTestPermissions, IsSuccess, _ALTestSuite.Name,
            _CurrentTestMethodLine.GetFilter("Line No."));
    end;
}
