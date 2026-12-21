page 6184829 "NPR DK SAFT Setup Step"
{
    Caption = 'DK SAF-T Setup';
    PageType = CardPart;
    SourceTable = "NPR DK Fiscalization Setup";
    SourceTableTemporary = true;
    Extensible = false;
    UsageCategory = None;

    layout
    {
        area(Content)
        {
            group(SAFTCash)
            {
                Caption = 'SAF-T Setup';
                field("SAF-T Audit File Sender"; Rec."SAF-T Audit File Sender")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the SAF-T Audit File Sender.';
                }
                field("SAF-T Contact No."; Rec."SAF-T Contact No.")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the SAF-T Contact No.';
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

    internal procedure CreateSAFTData()
    begin
        if not Rec.FindFirst() then
            exit;
        if not _DKFiscalizationSetup.Get() then
            _DKFiscalizationSetup.Init();
        _DKFiscalizationSetup."SAF-T Audit File Sender" := Rec."SAF-T Audit File Sender";
        _DKFiscalizationSetup."SAF-T Contact No." := Rec."SAF-T Contact No.";
        if not _DKFiscalizationSetup.Insert() then
            _DKFiscalizationSetup.Modify();
    end;

    local procedure CheckIsDataPopulated(): Boolean
    begin
        if not Rec.Get() then
            exit(false);
        exit((Format(Rec."SAF-T Audit File Sender") <> '') and (Format(Rec."SAF-T Contact No.") <> ''))
    end;

    internal procedure IsDataPopulated(): Boolean
    begin
        exit(CheckIsDataPopulated());
    end;

    var
        _DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        _RealCopied: Boolean;
}
