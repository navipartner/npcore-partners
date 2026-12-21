page 6184801 "NPR DK Enable Fiscal Step"
{
    Caption = 'DK Enable Fiscal';
    PageType = CardPart;
    SourceTable = "NPR DK Fiscalization Setup";
    SourceTableTemporary = true;
    Extensible = false;
    UsageCategory = None;

    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'Enable Danish Fiscalization';
                field("Enable DK Fiscal"; Rec."Enable DK Fiscal")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Enable or disable Danish fiscalization.';
                }
            }
        }
    }

    trigger OnOpenPage()
    begin
        if not Rec.Get() then begin
            Rec.Init();
            Rec.Insert();
        end;
    end;

    internal procedure CopyRealToTemp()
    begin
        if _RealCopied then
            exit;
        _RealCopied := true;
        if not _DKFiscalizationSetup.Get() then
            exit;
        Rec.TransferFields(_DKFiscalizationSetup);
        if not Rec.Insert() then
            Rec.Modify();
    end;

    internal procedure CreateDKFiscalEnableData()
    var
        ApplicationAreaMgmtFacade: Codeunit "Application Area Mgmt. Facade";
        WasEnabled: Boolean;
    begin
        if not Rec.FindFirst() then
            exit;
        if not _DKFiscalizationSetup.Get() then
            _DKFiscalizationSetup.Init();
        WasEnabled := _DKFiscalizationSetup."Enable DK Fiscal";
        _DKFiscalizationSetup."Enable DK Fiscal" := Rec."Enable DK Fiscal";
        if not _DKFiscalizationSetup.Insert() then
            _DKFiscalizationSetup.Modify();
        if WasEnabled <> Rec."Enable DK Fiscal" then
            ApplicationAreaMgmtFacade.RefreshExperienceTierCurrentCompany();
    end;

    local procedure CheckIsDataPopulated(): Boolean
    begin
        if not Rec.Get() then
            exit(false);
        exit(Rec."Enable DK Fiscal");
    end;

    internal procedure IsDataPopulated(): Boolean
    begin
        exit(CheckIsDataPopulated());
    end;

    var
        _DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        _RealCopied: Boolean;
}
