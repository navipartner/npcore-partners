codeunit 90101 "NPR Action Int Bridge Driver"
{
    Subtype = Test;
    TestIsolation = Function;
    TestPermissions = Disabled;

    var
        _Bridge: Codeunit "NPR POS Bridge Action Int.";

    trigger OnRun()
    begin
        _Bridge.InitializeBase();
    end;

    [Test] procedure Session01() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session02() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session03() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session04() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session05() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session06() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session07() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session08() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session09() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session10() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session11() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session12() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session13() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session14() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session15() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session16() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session17() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session18() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session19() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session20() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session21() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session22() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session23() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session24() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session25() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session26() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session27() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session28() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session29() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session30() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session31() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session32() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session33() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session34() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session35() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session36() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session37() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session38() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session39() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session40() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session41() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session42() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session43() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session44() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session45() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session46() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session47() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session48() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session49() begin _Bridge.RunSessionLoop(); end;
    [Test] procedure Session50() begin _Bridge.RunSessionLoop(); end;
}
