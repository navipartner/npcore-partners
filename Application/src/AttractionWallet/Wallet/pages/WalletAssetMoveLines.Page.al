page 6248734 "NPR WalletAssetMoveLines"
{
    Extensible = False;
    PageType = ListPart;
    UsageCategory = None;
    SourceTable = "NPR WalletAssetLine";
    SourceTableTemporary = true;
    Editable = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    Caption = 'Assets';

    layout
    {
        area(Content)
        {
            repeater(Assets)
            {
                field(Type; Rec.Type)
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the type of the asset.';
                    StyleExpr = _RowStyle;
                }
                field(ReferenceNumber; Rec.LineTypeReference)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Reference Number';
                    ToolTip = 'Specifies the reference number of the asset, such as the ticket number or the member card number.';
                    StyleExpr = _RowStyle;
                }
                field(Description; Rec.Description)
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the description of the asset.';
                    StyleExpr = _RowStyle;
                }
                field(Owner; _IsOwner)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Owner';
                    ToolTip = 'Specifies whether this wallet owns the asset. A move changes the holder, not the owner.';
                    StyleExpr = _RowStyle;
                }
                field(Unusable; _IsUnusable)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Unusable';
                    ToolTip = 'Specifies whether the asset can no longer be used, for example because it is blocked, used up or expired. Such an asset cannot be moved.';
                    StyleExpr = _RowStyle;
                }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(MoveToOtherWallet)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Move to Other Wallet';
                ToolTip = 'Moves the selected assets to the wallet on the other side. A move changes the holder, not the owner.';
                Image = TransferOrder;
                Scope = Repeater;

                trigger OnAction()
                begin
                    MoveSelected();
                end;
            }
            action(History)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Owner and Holder History';
                ToolTip = 'Shows the wallets that have held the asset, and their roles.';
                Image = History;
                Scope = Repeater;

                trigger OnAction()
                var
                    AssetHistory: Page "NPR WalletAssetHistory";
                begin
                    AssetHistory.SetAsset(Rec.EntryNo);
                    AssetHistory.RunModal();
                end;
            }
        }
    }

    trigger OnAfterGetRecord()
    var
        WalletAgent: Codeunit "NPR AttractionWallet";
    begin
        // Not cached, so a block or refund made elsewhere shows on the next redraw.
        _IsOwner := WalletAgent.IsAssetOwner(_WalletEntryNo, Rec.Type, Rec.LineTypeSystemId);
        _IsUnusable := WalletAgent.IsAssetDead(Rec.Type, Rec.LineTypeSystemId);

        _RowStyle := Format(PageStyle::Standard);
        if (_IsUnusable) then
            _RowStyle := Format(PageStyle::Attention);
    end;

    // Each side also gets the other side's rows, so a move reloads both sides.
    internal procedure ShareAssets(var TempAsset: Record "NPR WalletAssetLine" temporary; var TempOtherAssetParam: Record "NPR WalletAssetLine" temporary)
    begin
        Rec.Copy(TempAsset, true);
        TempOtherAsset.Copy(TempOtherAssetParam, true);
    end;

    internal procedure SetWallets(WalletEntryNo: Integer; OtherWallet: Record "NPR AttractionWallet"; OtherWalletCaption: Text)
    begin
        _WalletEntryNo := WalletEntryNo;
        _OtherWallet := OtherWallet;
        _OtherWalletCaption := OtherWalletCaption;

        LoadAssets(_WalletEntryNo, Rec);
        if (Rec.FindFirst()) then;
        CurrPage.Update(false);
    end;

    internal procedure MoveSelected()
    var
        TempAsset: Record "NPR WalletAssetLine" temporary;
    begin
        GetSelectedAssets(TempAsset);
        MoveAssets(TempAsset);
    end;

    internal procedure MoveAll()
    var
        TempAsset: Record "NPR WalletAssetLine" temporary;
    begin
        GetUsableAssets(TempAsset);
        MoveAssets(TempAsset);
    end;

    internal procedure MoveAssets(var TempAsset: Record "NPR WalletAssetLine" temporary)
    var
        WalletAgent: Codeunit "NPR AttractionWallet";
        NoWalletErr: Label 'No wallet is selected in %1.', Comment = '%1 = Wallet 1 (Move From) or Wallet 2 (Move To)';
        WalletExpiredErr: Label 'Wallet %1 has expired, so assets cannot be moved to it.', Comment = '%1 = wallet reference number';
        AssetNotUsableErr: Label '%1 %2 is not usable, so it cannot be moved.', Comment = '%1 = asset type, %2 = asset reference number';
    begin
        if (_OtherWallet.EntryNo = 0) then
            Error(NoWalletErr, _OtherWalletCaption);

        if (TempAsset.IsEmpty()) then
            exit;

        if (WalletAgent.IsWalletExpired(_OtherWallet)) then
            Error(WalletExpiredErr, _OtherWallet.ReferenceNumber);

        if (not WalletAgent.AreAssetsAlive(TempAsset)) then
            Error(AssetNotUsableErr, TempAsset.Type, TempAsset.LineTypeReference);

        WalletAgent.MoveAssetsToWallet(_OtherWallet.EntryNo, TempAsset);

        // UpdatePropagation = Both redraws the other side.
        LoadAssets(_WalletEntryNo, Rec);
        LoadAssets(_OtherWallet.EntryNo, TempOtherAsset);
        if (Rec.FindFirst()) then;
        CurrPage.Update(false);
    end;

    local procedure LoadAssets(WalletEntryNo: Integer; var TempAsset: Record "NPR WalletAssetLine" temporary)
    var
        WalletAgent: Codeunit "NPR AttractionWallet";
    begin
        TempAsset.Reset();
        TempAsset.DeleteAll();

        if (WalletEntryNo <> 0) then
            WalletAgent.GetHolderAssetLines(WalletEntryNo, TempAsset);
    end;

    local procedure GetSelectedAssets(var TempSelectedAsset: Record "NPR WalletAssetLine" temporary)
    var
        TempAsset: Record "NPR WalletAssetLine" temporary;
    begin
        TempAsset.Copy(Rec, true);
        CurrPage.SetSelectionFilter(TempAsset);
        CopyAssets(TempAsset, TempSelectedAsset);
    end;

    local procedure GetUsableAssets(var TempUsableAsset: Record "NPR WalletAssetLine" temporary)
    var
        TempAsset: Record "NPR WalletAssetLine" temporary;
        WalletAgent: Codeunit "NPR AttractionWallet";
    begin
        TempUsableAsset.Reset();
        TempUsableAsset.DeleteAll();
        TempAsset.Copy(Rec, true);
        TempAsset.Reset();
        if (TempAsset.FindSet()) then
            repeat
                if (not WalletAgent.IsAssetDead(TempAsset.Type, TempAsset.LineTypeSystemId)) then begin
                    TempUsableAsset := TempAsset;
                    TempUsableAsset.Insert();
                end;
            until (TempAsset.Next() = 0);
    end;

    local procedure CopyAssets(var TempFromAsset: Record "NPR WalletAssetLine" temporary; var TempToAsset: Record "NPR WalletAssetLine" temporary)
    begin
        TempToAsset.Reset();
        TempToAsset.DeleteAll();
        if (TempFromAsset.FindSet()) then
            repeat
                TempToAsset := TempFromAsset;
                TempToAsset.Insert();
            until (TempFromAsset.Next() = 0);
    end;

    var
        TempOtherAsset: Record "NPR WalletAssetLine" temporary;
        _OtherWallet: Record "NPR AttractionWallet";
        _OtherWalletCaption: Text;
        _WalletEntryNo: Integer;
        _IsOwner: Boolean;
        _IsUnusable: Boolean;
        _RowStyle: Text;
}
