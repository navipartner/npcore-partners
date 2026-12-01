page 6248733 "NPR WalletAssetMove"
{
    Extensible = False;
    PageType = ListPlus;
    ApplicationArea = NPRRetail;
    UsageCategory = Tasks;
    Caption = 'Move Wallet Assets';
    AdditionalSearchTerms = 'Transfer Wallet Assets';

    layout
    {
        area(Content)
        {
            group(Scanning)
            {
                Caption = 'Scan';
                field(ScanReference; _ScanReference)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Wallet or Asset';
                    ToolTip = 'Specifies a wallet or an asset to scan. A wallet is shown on one of the sides, and an asset is moved to Wallet 2 (Move To).';

                    trigger OnValidate()
                    begin
                        Scan(_ScanReference);
                        _ScanReference := '';
                    end;
                }
            }
            group(Wallets)
            {
                ShowCaption = false;
                group(Wallet1Group)
                {
                    Caption = 'Wallet 1 (Move From)';
                    field(Wallet1Reference; _Wallet1Reference)
                    {
                        ApplicationArea = NPRRetail;
                        Caption = 'Reference Number';
                        ToolTip = 'Specifies the reference number of the wallet to move assets from.';

                        trigger OnValidate()
                        begin
                            ShowWallet1(FindWallet(_Wallet1Reference));
                        end;

                        trigger OnLookup(var Text: Text): Boolean
                        begin
                            exit(LookupWallet(Text));
                        end;
                    }
                    field(Wallet1Name; _Wallet1.Description)
                    {
                        ApplicationArea = NPRRetail;
                        Caption = 'Name';
                        ToolTip = 'Specifies the name of the wallet to move assets from.';
                        Editable = false;
                    }
                }
                group(Wallet2Group)
                {
                    Caption = 'Wallet 2 (Move To)';
                    field(Wallet2Reference; _Wallet2Reference)
                    {
                        ApplicationArea = NPRRetail;
                        Caption = 'Reference Number';
                        ToolTip = 'Specifies the reference number of the wallet to move assets to.';

                        trigger OnValidate()
                        begin
                            ShowWallet2(FindWallet(_Wallet2Reference));
                        end;

                        trigger OnLookup(var Text: Text): Boolean
                        begin
                            exit(LookupWallet(Text));
                        end;
                    }
                    field(Wallet2Name; _Wallet2.Description)
                    {
                        ApplicationArea = NPRRetail;
                        Caption = 'Name';
                        ToolTip = 'Specifies the name of the wallet to move assets to.';
                        Editable = false;
                    }
                }
            }
            group(Assets)
            {
                ShowCaption = false;
                part(Wallet1Assets; "NPR WalletAssetMoveLines")
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Wallet 1 (Move From)';
                    UpdatePropagation = Both;
                }
                part(Wallet2Assets; "NPR WalletAssetMoveLines")
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Wallet 2 (Move To)';
                    UpdatePropagation = Both;
                }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(MoveSelectedToWallet2)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Move Selected to Wallet 2';
                ToolTip = 'Moves the selected assets to the other wallet. A move changes the holder, not the owner.';
                Image = NextRecord;
                Promoted = true;
                PromotedCategory = Process;
                PromotedOnly = true;

                trigger OnAction()
                begin
                    CurrPage.Wallet1Assets.Page.MoveSelected();
                end;
            }
            action(MoveAllToWallet2)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Move All to Wallet 2';
                ToolTip = 'Moves all the usable assets to the other wallet. A move changes the holder, not the owner.';
                Image = NextSet;
                Promoted = true;
                PromotedCategory = Process;
                PromotedOnly = true;

                trigger OnAction()
                begin
                    CurrPage.Wallet1Assets.Page.MoveAll();
                end;
            }
            action(MoveSelectedToWallet1)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Move Selected to Wallet 1';
                ToolTip = 'Moves the selected assets to the other wallet. A move changes the holder, not the owner.';
                Image = PreviousRecord;
                Promoted = true;
                PromotedCategory = Process;
                PromotedOnly = true;

                trigger OnAction()
                begin
                    CurrPage.Wallet2Assets.Page.MoveSelected();
                end;
            }
            action(MoveAllToWallet1)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Move All to Wallet 1';
                ToolTip = 'Moves all the usable assets to the other wallet. A move changes the holder, not the owner.';
                Image = PreviousSet;
                Promoted = true;
                PromotedCategory = Process;
                PromotedOnly = true;

                trigger OnAction()
                begin
                    CurrPage.Wallet2Assets.Page.MoveAll();
                end;
            }
            action("Clear")
            {
                ApplicationArea = NPRRetail;
                Caption = 'Clear';
                ToolTip = 'Clears both wallets from the page so you can start over. Assets that were moved stay where they are.';
                Image = ClearLog;
                Promoted = true;
                PromotedCategory = Process;
                PromotedOnly = true;

                trigger OnAction()
                var
                    NoWallet: Record "NPR AttractionWallet";
                begin
                    _ScanReference := '';
                    ShowWallet1(NoWallet);
                    ShowWallet2(NoWallet);
                end;
            }
        }
    }

    trigger OnOpenPage()
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAgent: Codeunit "NPR AttractionWallet";
    begin
        CurrPage.Wallet1Assets.Page.ShareAssets(TempWallet1Asset, TempWallet2Asset);
        CurrPage.Wallet2Assets.Page.ShareAssets(TempWallet2Asset, TempWallet1Asset);

        // An expired wallet can only be moved from.
        if (_StartWalletEntryNo <> 0) then
            if (Wallet.Get(_StartWalletEntryNo)) then begin
                if (_StartInWallet1 or WalletAgent.IsWalletExpired(Wallet)) then
                    ShowWallet1(Wallet)
                else
                    ShowWallet2(Wallet);
                exit;
            end;

        ShowWallets();
    end;

    internal procedure SetWallet1(WalletEntryNo: Integer)
    begin
        _StartWalletEntryNo := WalletEntryNo;
        _StartInWallet1 := true;
    end;

    internal procedure SetWallet2(WalletEntryNo: Integer)
    begin
        _StartWalletEntryNo := WalletEntryNo;
        _StartInWallet1 := false;
    end;

    local procedure Scan(Reference: Text)
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAgent: Codeunit "NPR AttractionWallet";
        TempAsset: Record "NPR WalletAssetLine" temporary;
        AssetType: Enum "NPR WalletLineType";
        AssetSystemId: Guid;
    begin
        if (Reference = '') then
            exit;

        if (WalletAgent.FindAssetByReference(Reference, AssetType, AssetSystemId)) then begin
            TempAsset.EntryNo := 1;
            TempAsset.Type := AssetType;
            TempAsset.LineTypeSystemId := AssetSystemId;
            TempAsset.LineTypeReference := CopyStr(Reference, 1, MaxStrLen(TempAsset.LineTypeReference));
            TempAsset.Insert();
            // Moves the asset to Wallet 2 from whichever wallet holds it.
            CurrPage.Wallet1Assets.Page.MoveAssets(TempAsset);
            exit;
        end;

        // Fills Wallet 2 first, where scanned assets go. An expired wallet can only be moved from.
        Wallet := FindWallet(Reference);
        if ((_Wallet2.EntryNo = 0) and (not WalletAgent.IsWalletExpired(Wallet))) then
            ShowWallet2(Wallet)
        else
            ShowWallet1(Wallet);
    end;

    // Finds expired wallets too, so assets can be moved out of them.
    local procedure FindWallet(Reference: Text) Wallet: Record "NPR AttractionWallet"
    var
        WalletCreate: Codeunit "NPR AttractionWalletCreate";
    begin
        if (Reference = '') then
            exit;

        WalletCreate.GetWalletByReferenceOrExtRef(CopyStr(Reference, 1, 50), Wallet, false);
    end;

    local procedure LookupWallet(var Text: Text): Boolean
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        if (Page.RunModal(Page::"NPR AttractionWalletList", Wallet) <> Action::LookupOK) then
            exit(false);

        Text := Wallet.ReferenceNumber;
        exit(true);
    end;

    local procedure ShowWallet1(Wallet: Record "NPR AttractionWallet")
    begin
        ValidateDifferentWallets(Wallet, _Wallet2);
        _Wallet1 := Wallet;
        _Wallet1Reference := Wallet.ReferenceNumber;
        ShowWallets();
    end;

    local procedure ShowWallet2(Wallet: Record "NPR AttractionWallet")
    begin
        ValidateDifferentWallets(Wallet, _Wallet1);
        _Wallet2 := Wallet;
        _Wallet2Reference := Wallet.ReferenceNumber;
        ShowWallets();
    end;

    // Each side needs the other side's wallet as its move target.
    local procedure ShowWallets()
    begin
        CurrPage.Wallet1Assets.Page.SetWallets(_Wallet1.EntryNo, _Wallet2, _Wallet2Caption);
        CurrPage.Wallet2Assets.Page.SetWallets(_Wallet2.EntryNo, _Wallet1, _Wallet1Caption);
    end;

    local procedure ValidateDifferentWallets(Wallet: Record "NPR AttractionWallet"; OtherWallet: Record "NPR AttractionWallet")
    var
        SameWalletErr: Label 'Wallet %1 is already shown on the other side.', Comment = '%1 = wallet reference number';
    begin
        if ((Wallet.EntryNo <> 0) and (Wallet.EntryNo = OtherWallet.EntryNo)) then
            Error(SameWalletErr, Wallet.ReferenceNumber);
    end;

    var
        TempWallet1Asset: Record "NPR WalletAssetLine" temporary;
        TempWallet2Asset: Record "NPR WalletAssetLine" temporary;
        _Wallet1: Record "NPR AttractionWallet";
        _Wallet2: Record "NPR AttractionWallet";
        _Wallet1Reference: Text[100];
        _Wallet2Reference: Text[100];
        _ScanReference: Text[100];
        _StartWalletEntryNo: Integer;
        _StartInWallet1: Boolean;
        _Wallet1Caption: Label 'Wallet 1 (Move From)';
        _Wallet2Caption: Label 'Wallet 2 (Move To)';
}
