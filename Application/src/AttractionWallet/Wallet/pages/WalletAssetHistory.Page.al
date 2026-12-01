page 6248735 "NPR WalletAssetHistory"
{
    Extensible = False;
    PageType = List;
    UsageCategory = None;
    SourceTable = "NPR WalletAssetLineReference";
    SourceTableView = sorting(EntryNo) order(ascending);
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Caption = 'Owner and Holder History';

    layout
    {
        area(Content)
        {
            repeater(Holders)
            {
                field(ReceivedAt; Rec.SystemCreatedAt)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Received At';
                    ToolTip = 'Specifies when the wallet received the asset.';
                }
                field(WalletReference; _WalletReference)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Wallet Reference Number';
                    ToolTip = 'Specifies the reference number of the wallet.';
                }
                field(WalletName; _WalletName)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Wallet Name';
                    ToolTip = 'Specifies the name of the wallet.';
                }
                field(Role; _Role)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Role';
                    ToolTip = 'Specifies whether the wallet owns the asset, holds it now, or held it earlier. A move changes the holder, not the owner.';
                }
                field(MovedOnAt; _MovedOnAt)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Moved On At';
                    ToolTip = 'Specifies when the asset moved to the next wallet.';
                }
            }
        }
    }

    trigger OnOpenPage()
    var
        HistoryCaption: Label 'Owner and Holder History - %1 %2', Comment = '%1 = asset type, %2 = asset reference number';
    begin
        Rec.FilterGroup(2);
        Rec.SetFilter(WalletAssetLineEntryNo, '=%1', _AssetEntryNo);
        Rec.FilterGroup(0);

        if (_AssetLine.Get(_AssetEntryNo)) then
            CurrPage.Caption(StrSubstNo(HistoryCaption, _AssetLine.Type, _AssetLine.LineTypeReference));
    end;

    trigger OnAfterGetRecord()
    var
        Wallet: Record "NPR AttractionWallet";
        NextHolder: Record "NPR WalletAssetLineReference";
        WalletAgent: Codeunit "NPR AttractionWallet";
        IsOwner: Boolean;
        IsHolder: Boolean;
        OwnerAndHolderLbl: Label 'Owner and holder';
        OwnerLbl: Label 'Owner';
        HolderLbl: Label 'Holder';
        EarlierHolderLbl: Label 'Earlier holder';
    begin
        _WalletReference := '';
        _WalletName := '';
        _MovedOnAt := 0DT;

        Wallet.SetLoadFields(ReferenceNumber, Description);
        if (Wallet.Get(Rec.WalletEntryNo)) then begin
            _WalletReference := Wallet.ReferenceNumber;
            _WalletName := Wallet.Description;
        end;

        if (Rec.SupersededBy <> 0) then
            if (NextHolder.Get(Rec.SupersededBy)) then
                _MovedOnAt := NextHolder.SystemCreatedAt;

        IsOwner := WalletAgent.IsAssetOwner(Rec.WalletEntryNo, _AssetLine.Type, _AssetLine.LineTypeSystemId);
        IsHolder := (Rec.SupersededBy = 0);
        case true of
            IsOwner and IsHolder:
                _Role := OwnerAndHolderLbl;
            IsOwner:
                _Role := OwnerLbl;
            IsHolder:
                _Role := HolderLbl;
            else
                _Role := EarlierHolderLbl;
        end;
    end;

    internal procedure SetAsset(AssetEntryNo: Integer)
    begin
        _AssetEntryNo := AssetEntryNo;
    end;

    var
        _AssetLine: Record "NPR WalletAssetLine";
        _AssetEntryNo: Integer;
        _WalletReference: Code[50];
        _WalletName: Text[100];
        _Role: Text;
        _MovedOnAt: DateTime;
}
