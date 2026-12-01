page 6184790 "NPR NO Enable Fiscal Step"
{
    Caption = 'NO Enable Fiscal';
    PageType = CardPart;
    SourceTable = "NPR NO Fiscalization Setup";
    SourceTableTemporary = true;
    Extensible = false;
    UsageCategory = None;
    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'Enable Norwegian Fiscalization';
                field("Enable NO Fiscal"; Rec."Enable NO Fiscal")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Enable or disable Norwegian fiscalization.';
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
        if not _NOFiscalizationSetup.Get() then
            exit;
        Rec.TransferFields(_NOFiscalizationSetup);
        if not Rec.Insert() then
            Rec.Modify();
    end;

    internal procedure CreateNOFiscalEnableData()
    begin
        if not Rec.FindFirst() then
            exit;
        if not _NOFiscalizationSetup.Get() then
            _NOFiscalizationSetup.Init();
        _NOFiscalizationSetup."Enable NO Fiscal" := Rec."Enable NO Fiscal";
        if not _NOFiscalizationSetup.Insert() then
            _NOFiscalizationSetup.Modify();
    end;

    local procedure CheckIsDataPopulated(): Boolean
    begin
        if not Rec.Get() then
            exit(false);
        exit(Rec."Enable NO Fiscal");
    end;

    internal procedure IsDataPopulated(): Boolean
    begin
        exit(CheckIsDataPopulated());
    end;

    var
        _NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        _RealCopied: Boolean;
}
