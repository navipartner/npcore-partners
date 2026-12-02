codeunit 6185062 "NPR AttractionWallet"
{
    Access = Internal;
    internal procedure IsWalletEnabled(): boolean
    var
        Setup: Record "NPR WalletAssetSetup";
    begin
        if (not Setup.Get()) then
            Setup.Init();

        exit(Setup.Enabled);
    end;

    internal procedure IsEndOfSalePrintEnabled(): boolean
    var
        Setup: Record "NPR WalletAssetSetup";
    begin
        if (not Setup.Get()) then
            Setup.Init();

        exit(Setup.EnableEndOfSalePrint and Setup.Enabled);
    end;

    // Wallets Created per quantity when source is a Wallet Template Addon
    [CommitBehavior(CommitBehavior::Error)]
    internal procedure CreateAssetsFromPosSaleLine(POSSale: Record "NPR POS Sale"; SaleLinePOS: Record "NPR POS Sale Line")
    var
        IntermediaryWalletLine: Record "NPR AttractionWalletSaleLine";
        WalletEntryNoList: List of [Integer];
    begin
        if (not IsWalletEnabled()) then
            exit;

        IntermediaryWalletLine.SetCurrentKey(SaleHeaderSystemId, LineNumber);
        IntermediaryWalletLine.SetFilter(SaleHeaderSystemId, '=%1', POSSale.SystemId);
        IntermediaryWalletLine.SetFilter(LineNumber, '=%1', SaleLinePOS."Line No.");
        IntermediaryWalletLine.SetFilter(ActionType, '=%1', IntermediaryWalletLine.ActionType::CREATE);
        if (IntermediaryWalletLine.IsEmpty()) then
            exit;

        CreateWallets(POSSale.SystemId, SaleLinePOS."Line No.", SaleLinePOS.Quantity, SaleLinePOS."No.", WalletEntryNoList);
        CreateAssets(WalletEntryNoList, POSSale."Sales Ticket No.", SaleLinePOS."Line No.", SaleLinePOS."No.", SaleLinePOS.Quantity);
        AddReferencesToWalletFromPosSale(POSSale, WalletEntryNoList);

    end;

    [CommitBehavior(CommitBehavior::Error)]
    internal procedure RevokeAssetsFromPosSaleLine(POSSale: Record "NPR POS Sale"; LineNumber: Integer)
    var
        IntermediaryWalletLine: Record "NPR AttractionWalletSaleLine";
    begin
        if (not IsWalletEnabled()) then
            exit;

        IntermediaryWalletLine.SetCurrentKey(SaleHeaderSystemId, LineNumber);
        IntermediaryWalletLine.SetFilter(SaleHeaderSystemId, '=%1', POSSale.SystemId);
        IntermediaryWalletLine.SetFilter(LineNumber, '=%1', LineNumber);
        IntermediaryWalletLine.SetFilter(ActionType, '=%1|=%2', IntermediaryWalletLine.ActionType::REVOKE, IntermediaryWalletLine.ActionType::REVOKE_AND_REMOVE_HOLDER);
        if (IntermediaryWalletLine.IsEmpty()) then
            exit;

        IntermediaryWalletLine.FindSet();
        repeat
            case IntermediaryWalletLine.AssetTableId of
                Database::"NPR NpDc Coupon":
                    RevokeCouponAssets(IntermediaryWalletLine);
                Database::"NPR TM Ticket":
                    RevokeTicketAssets(IntermediaryWalletLine);
                Database::"NPR NpRv Voucher":
                    RevokeVoucherAssets(IntermediaryWalletLine);
                Database::"NPR MM Member Card":
                    RevokeMembershipCardAssets(IntermediaryWalletLine);
            end;

        until (IntermediaryWalletLine.Next() = 0);

    end;

    [CommitBehavior(CommitBehavior::Error)]
    internal procedure AddNewWalletAsLineAsset(OwnerWallet: Record "NPR AttractionWallet") WalletEntryNo: Integer
    var
        OwnerWalletAssetHeader: Record "NPR WalletAssetHeader";
        OwnerWalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        NewWalletAssetHeader: Record "NPR WalletAssetHeader";
        AssetEntryNo: Integer;
    begin
        OwnerWalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        OwnerWalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', OwnerWallet.SystemId);
        if (not OwnerWalletAssetHeaderRef.FindSet()) then
            exit(0);

        if (not OwnerWalletAssetHeader.Get(OwnerWalletAssetHeaderRef.WalletHeaderEntryNo)) then
            exit(0);

        WalletEntryNo := CreateWallet(NewWalletAssetHeader);
        AssetEntryNo := AddWalletAsLineAsset(OwnerWalletAssetHeader, WalletEntryNo);

        AddAssetToWallet(AssetEntryNo, OwnerWallet.EntryNo);
    end;

    internal procedure PrintWallets(TableId: Integer; SystemId: Guid; PrintContext: Enum "NPR WalletPrintType")
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        AssetLine: Record "NPR WalletAssetLine";
        AssetHeader: Record "NPR WalletAssetHeader";
        WalletEntryNoList: List of [Integer];
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        if (not IsWalletEnabled()) then
            exit;

        Sentry.StartSpan(Span, 'bc.pos.wallet.print');

        // Assets Owned by receipt number
        WalletAssetHeaderRef.SetCurrentKey(LinkToReference, SupersededBy);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', TableId);
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', SystemId);
        WalletAssetHeaderRef.SetFilter(SupersededBy, '=%1', 0);
        if (WalletAssetHeaderRef.FindSet()) then begin
            repeat
                AssetHeader.Get(WalletAssetHeaderRef.WalletHeaderEntryNo);

                AssetLine.SetCurrentKey(TransactionId);
                AssetLine.SetFilter(TransactionId, '=%1', AssetHeader.TransactionId);
                AssetLine.SetFilter(Type, '=%1', AssetLine.Type::WALLET);
                if (AssetLine.FindSet()) then
                    repeat
                        Wallet.Reset();
                        Wallet.GetBySystemId(AssetLine.LineTypeSystemId);
                        if (not WalletEntryNoList.Contains(Wallet.EntryNo)) then
                            WalletEntryNoList.Add(Wallet.EntryNo);

                    until (AssetLine.Next() = 0);
            until (WalletAssetHeaderRef.Next() = 0);
        end;

        if (WalletEntryNoList.Count() > 0) then
            PrintWalletsInternal(WalletEntryNoList, PrintContext);

        Span.Finish();
    end;

    internal procedure PrintWallets(WalletEntryNoList: List of [Integer]; PrintContext: Enum "NPR WalletPrintType")
    begin
        if (not IsWalletEnabled()) then
            exit;

        if (WalletEntryNoList.Count() > 0) then
            PrintWalletsInternal(WalletEntryNoList, PrintContext);
    end;

    internal procedure PrintWallet(WalletEntryNo: Integer; PrintContext: Enum "NPR WalletPrintType")
    var
        WalletEntryNoList: List of [Integer];
    begin
        if (not IsWalletEnabled()) then
            exit;

        WalletEntryNoList.Add(WalletEntryNo);
        PrintWalletsInternal(WalletEntryNoList, PrintContext);
    end;

    internal procedure IsTicketInWallet(Ticket: Record "NPR TM Ticket"): boolean
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
    begin
        if (not IsWalletEnabled()) then
            exit;

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', WalletAssetLine.Type::Ticket);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', Ticket.SystemId);
        exit(not WalletAssetLine.IsEmpty());
    end;

    // ********* Local functions
    local procedure AddReferencesToWalletFromPosSale(POSSale: Record "NPR POS Sale"; WalletEntryNoList: List of [Integer])
    var
        WalletEntryNo: Integer;
    begin
        foreach WalletEntryNo in WalletEntryNoList do
            AddReferencesToWalletFromPosSale(POSSale, WalletEntryNo);
    end;

    local procedure AddReferencesToWalletFromPosSale(POSSale: Record "NPR POS Sale"; WalletEntryNo: Integer)
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        WalletAssetHeader: Record "NPR WalletAssetHeader";
        Wallet: Record "NPR AttractionWallet";
    begin
        Wallet.Get(WalletEntryNo);
        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', Wallet.SystemId);
        if (WalletAssetHeaderRef.FindFirst()) then begin
            WalletAssetHeader.Get(WalletAssetHeaderRef.WalletHeaderEntryNo);
            AddPosSaleHeaderReference(WalletAssetHeader.EntryNo, POSSale);
            AddCustomerHeaderReference(WalletAssetHeader.EntryNo, POSSale."Customer No.");
            AddCustomerMemberCards(WalletAssetHeader.EntryNo, POSSale."Customer No.");

            AddWalletAsLineAsset(WalletAssetHeader, WalletEntryNo);
        end;

    end;

    local procedure CreateAssets(var WalletEntryNoList: List of [Integer]; SalesTicketNo: Code[20]; SaleLineNo: Integer; SalesItemNo: Code[20]; SalesQuantity: Decimal)
    var
        Item: Record Item;
        ReservationRequest: Record "NPR TM Ticket Reservation Req.";
        WalletCoupon: Record "NPR WalletCouponSetup";
        MembershipSalesSetup: Record "NPR MM Members. Sales Setup";
        InfoCapture: Record "NPR MM Member Info Capture";
        Quantity: Integer;
    begin

        if (WalletEntryNoList.Count() = 0) then
            exit;

        if (not Item.Get(SalesItemNo)) then
            exit;

        Quantity := Round(SalesQuantity, 1);

        if (Item."NPR Ticket Type" <> '') then begin
            ReservationRequest.SetCurrentKey("Receipt No.", "Line No.");
            ReservationRequest.SetFilter("Receipt No.", '=%1', SalesTicketNo);
            ReservationRequest.SetFilter("Line No.", '=%1', SaleLineNo);
            ReservationRequest.SetFilter("Primary Request Line", '=%1', true);
            AddTicketAssets(WalletEntryNoList, ReservationRequest);
        end;

        WalletCoupon.SetFilter(TriggerOnItemNo, '=%1', SalesItemNo);
        if (WalletCoupon.FindFirst()) then
            AddCouponAssets(WalletEntryNoList, WalletCoupon."Coupon Type", SalesItemNo, Item.Description, Quantity, SalesTicketNo);

        MembershipSalesSetup.SetFilter("No.", '=%1', SalesItemNo);
        MembershipSalesSetup.SetFilter("Business Flow Type", '=%1', MembershipSalesSetup."Business Flow Type"::MEMBERSHIP);
        if (MembershipSalesSetup.FindFirst()) then begin
            InfoCapture.SetCurrentKey("Receipt No.", "Line No.");
            InfoCapture.SetFilter("Receipt No.", '=%1', SalesTicketNo);
            InfoCapture.SetFilter("Line No.", '=%1', SaleLineNo);
            AddMembershipCardAssets(WalletEntryNoList, InfoCapture);
        end;
    end;

    local procedure AddCustomerMemberCards(EntryNo: Integer; CustomerNo: Code[20])
    var
        Membership: Record "NPR MM Membership";
        MembershipRole: Record "NPR MM Membership Role";
        MembershipCard: Record "NPR MM Member Card";
    begin
        Membership.SetCurrentKey("Customer No.");
        Membership.SetFilter("Customer No.", '=%1', CustomerNo);
        Membership.SetFilter(Blocked, '=%1', false);
        if (Membership.FindFirst()) then begin

            MembershipRole.SetCurrentKey("Membership Entry No.");
            MembershipRole.SetFilter("Membership Entry No.", '=%1', Membership."Entry No.");
            MembershipRole.SetFilter(Blocked, '=%1', false);
            MembershipRole.SetFilter("Member Role", '=%1|=%2', MembershipRole."Member Role"::ADMIN, MembershipRole."Member Role"::GUARDIAN);
            if (MembershipRole.FindFirst()) then begin
                MembershipCard.SetCurrentKey("Membership Entry No.");
                MembershipCard.SetFilter("Membership Entry No.", '=%1', Membership."Entry No.");
                MembershipCard.SetFilter("Member Entry No.", '=%1', MembershipRole."Member Entry No.");
                MembershipCard.SetFilter(Blocked, '=%1', false);
                if (MembershipCard.FindSet()) then begin
                    repeat
                        AddMemberCardHeaderReference(EntryNo, MembershipCard);
                    until (MembershipCard.Next() = 0);
                end;
            end;
        end;
    end;

    local procedure RevokeMembershipCardAssets(var AssetLine: Record "NPR AttractionWalletSaleLine")
    begin

        if (AssetLine.ActionType = AssetLine.ActionType::REVOKE_AND_REMOVE_HOLDER) then
            RemoveAssetFromHolderWallets(Enum::"NPR WalletLineType"::MEMBERSHIP, AssetLine);
    end;

    internal procedure AddTicketsToWallet(WalletEntryNo: Integer; TicketIds: List of [Guid])
    var
        TicketId: Guid;
    begin
        foreach TicketId in TicketIds do
            AddTicketToWallet(WalletEntryNo, TicketId);
    end;

    local procedure RevokeTicketAssets(var AssetLine: Record "NPR AttractionWalletSaleLine")
    begin
        // Actual ticket revocation (un-allocation) logic handled elsewhere

        if (AssetLine.ActionType = AssetLine.ActionType::REVOKE_AND_REMOVE_HOLDER) then
            RemoveAssetFromHolderWallets(Enum::"NPR WalletLineType"::TICKET, AssetLine);

    end;

    internal procedure AddTicketToWallet(WalletEntryNo: Integer; TicketId: Guid)
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
        Ticket: Record "NPR TM Ticket";
        Item: Record Item;
    begin

        Ticket.GetBySystemId(TicketId);
        Item.Get(Ticket."Item No.");

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', ENUM::"NPR WalletLineType"::Ticket);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', Ticket.SystemId);
        if (not WalletAssetLine.FindFirst()) then begin
            WalletAssetLine.Init();
            WalletAssetLine.TransactionId := GetWalletTransactionId(WalletEntryNo);
            WalletAssetLine.ItemNo := Ticket."Item No.";
            WalletAssetLine.Description := Item.Description;
            WalletAssetLine.TransferControlledBy := ENUM::"NPR WalletRole"::Holder;
            WalletAssetLine.Type := ENUM::"NPR WalletLineType"::Ticket;
            WalletAssetLine.DocumentNumber := Ticket."Sales Receipt No.";
            if (WalletAssetLine.DocumentNumber = '') then
                WalletAssetLine.DocumentNumber := Ticket."Sales Header No.";

            WalletAssetLine.EntryNo := 0;
            WalletAssetLine.LineTypeSystemId := Ticket.SystemId;
            WalletAssetLine.LineTypeReference := Ticket."External Ticket No.";
            WalletAssetLine.Insert();
        end;

        AddAssetToWallet(WalletAssetLine.EntryNo, WalletEntryNo);
    end;

    local procedure AddTicketAssets(WalletEntryNoList: List of [Integer]; var ReservationRequest: Record "NPR TM Ticket Reservation Req.")
    var
        Ticket: Record "NPR TM Ticket";
        WalletEntryNo: Integer;
        WalletIndex: Integer;
    begin

        if (not ReservationRequest.FindSet()) then
            exit;

        repeat
            Ticket.SetCurrentKey("Ticket Reservation Entry No.");
            Ticket.SetFilter("Ticket Reservation Entry No.", '=%1', ReservationRequest."Entry No.");

            WalletIndex := 0;
            if (Ticket.FindSet()) then begin

                repeat
                    WalletIndex := WalletIndex MOD WalletEntryNoList.Count();
                    WalletEntryNoList.Get(WalletIndex + 1, WalletEntryNo);
                    WalletIndex += 1;

                    AddTicketToWallet(WalletEntryNo, Ticket.SystemId);
                until (Ticket.Next() = 0);
            end;
        until (ReservationRequest.Next() = 0);
    end;

    internal procedure AddCouponsToWallet(WalletEntryNo: Integer; CouponIds: List of [Guid]; ItemNo: Code[20]; DocumentNumber: Code[20])
    var
        CouponId: Guid;
    begin
        foreach CouponId in CouponIds do
            AddCouponToWallet(WalletEntryNo, CouponId, ItemNo, DocumentNumber);
    end;

    local procedure AddCouponToWallet(WalletEntryNo: Integer; CouponId: Guid; ItemNo: Code[20]; DocumentNumber: Code[20])
    var
        Coupon: Record "NPR NpDc Coupon";
        WalletAssetLine: Record "NPR WalletAssetLine";
    begin
        Coupon.GetBySystemId(CouponId);

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', ENUM::"NPR WalletLineType"::COUPON);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', Coupon.SystemId);
        if (not WalletAssetLine.FindFirst()) then begin
            WalletAssetLine.Init();
            WalletAssetLine.TransactionId := GetWalletTransactionId(WalletEntryNo);
            WalletAssetLine.ItemNo := ItemNo;
            WalletAssetLine.Description := Coupon.Description;
            WalletAssetLine.TransferControlledBy := ENUM::"NPR WalletRole"::Holder;
            WalletAssetLine.Type := ENUM::"NPR WalletLineType"::COUPON;
            WalletAssetLine.DocumentNumber := DocumentNumber;

            WalletAssetLine.EntryNo := 0;
            WalletAssetLine.LineTypeSystemId := Coupon.SystemId;
            WalletAssetLine.LineTypeReference := Coupon."Reference No.";
            WalletAssetLine.Insert();
        end;

        AddAssetToWallet(WalletAssetLine.EntryNo, WalletEntryNo);
    end;

    local procedure RevokeCouponAssets(var AssetLine: Record "NPR AttractionWalletSaleLine")
    var
        Coupon: Record "NPR NpDc Coupon";
        CouponManagement: Codeunit "NPR NpDc Coupon Mgt.";
    begin
        if (not Coupon.GetBySystemId(AssetLine.AssetSystemId)) then
            exit;

        CouponManagement.ArchiveCoupon(Coupon);

        if (AssetLine.ActionType = AssetLine.ActionType::REVOKE_AND_REMOVE_HOLDER) then
            RemoveAssetFromHolderWallets(Enum::"NPR WalletLineType"::COUPON, AssetLine);
    end;

    internal procedure AddVouchersToWallet(WalletEntryNo: Integer; VoucherIds: List of [Guid]; ItemNo: Code[20]; DocumentNumber: Code[20])
    var
        VoucherId: Guid;
    begin
        foreach VoucherId in VoucherIds do
            AddVoucherToWallet(WalletEntryNo, VoucherId, ItemNo, DocumentNumber);
    end;

    local procedure AddVoucherToWallet(WalletEntryNo: Integer; VoucherId: Guid; ItemNo: Code[20]; DocumentNumber: Code[20])
    var
        Voucher: Record "NPR NpRv Voucher";
        WalletAssetLine: Record "NPR WalletAssetLine";
    begin
        Voucher.GetBySystemId(VoucherId);

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', ENUM::"NPR WalletLineType"::VOUCHER);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', Voucher.SystemId);
        if (not WalletAssetLine.FindFirst()) then begin
            WalletAssetLine.Init();
            WalletAssetLine.TransactionId := GetWalletTransactionId(WalletEntryNo);
            WalletAssetLine.ItemNo := ItemNo;
            WalletAssetLine.Description := Voucher.Description;
            WalletAssetLine.TransferControlledBy := ENUM::"NPR WalletRole"::Holder;
            WalletAssetLine.Type := ENUM::"NPR WalletLineType"::VOUCHER;
            WalletAssetLine.DocumentNumber := DocumentNumber;

            WalletAssetLine.EntryNo := 0;
            WalletAssetLine.LineTypeSystemId := Voucher.SystemId;
            WalletAssetLine.LineTypeReference := Voucher."Reference No.";
            WalletAssetLine.Insert();
        end;

        AddAssetToWallet(WalletAssetLine.EntryNo, WalletEntryNo);
    end;

    local procedure RevokeVoucherAssets(var AssetLine: Record "NPR AttractionWalletSaleLine")
    begin
        // TODO - Voucher revocation logic to be implemented

        if (AssetLine.ActionType = AssetLine.ActionType::REVOKE_AND_REMOVE_HOLDER) then
            RemoveAssetFromHolderWallets(Enum::"NPR WalletLineType"::VOUCHER, AssetLine);
    end;

    local procedure AddCouponAssets(WalletEntryNoList: List of [Integer]; CouponType: Code[20]; ItemNo: Code[20]; Description: Text[100]; SalesQuantity: Decimal; DocumentNumber: Code[20])
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
        TempCoupon: Record "NPR NpDc Coupon" temporary;
        WalletCoupon: Codeunit "NPR AttractionWalletCoupon";
        WalletEntryNo: Integer;
        WalletIndex: Integer;
    begin
        WalletCoupon.IssueCoupons(CouponType, SalesQuantity, TempCoupon);
        if (not TempCoupon.FindSet()) then
            exit;

        WalletIndex := 0;
        repeat
            WalletIndex := WalletIndex MOD WalletEntryNoList.Count();
            WalletEntryNoList.Get(WalletIndex + 1, WalletEntryNo);
            WalletIndex += 1;

            WalletAssetLine.Init();
            WalletAssetLine.TransactionId := GetWalletTransactionId(WalletEntryNo);
            WalletAssetLine.ItemNo := ItemNo;
            WalletAssetLine.Description := Description;
            WalletAssetLine.TransferControlledBy := ENUM::"NPR WalletRole"::Holder;
            WalletAssetLine.Type := ENUM::"NPR WalletLineType"::Coupon;
            WalletAssetLine.DocumentNumber := DocumentNumber;

            WalletAssetLine.EntryNo := 0;
            WalletAssetLine.LineTypeSystemId := TempCoupon.SystemId;
            WalletAssetLine.LineTypeReference := TempCoupon."Reference No.";
            WalletAssetLine.Insert();

            AddAssetToWallet(WalletAssetLine.EntryNo, WalletEntryNo);
        until (TempCoupon.Next() = 0);
    end;

    internal procedure AddMemberCardsToWallet(WalletEntryNo: Integer; MemberCardIds: List of [Guid])
    var
        MemberCardId: Guid;
    begin
        foreach MemberCardId in MemberCardIds do
            AddMemberCardToWallet(WalletEntryNo, MemberCardId);
    end;

    internal procedure AddMemberCardToWallet(WalletEntryNo: Integer; MemberCardId: Guid)
    var
        MembershipCard: Record "NPR MM Member Card";
        Member: Record "NPR MM Member";
        WalletAssetLine: Record "NPR WalletAssetLine";
        MembershipEntry: Record "NPR MM Membership Entry";
    begin

        MembershipCard.GetBySystemId(MemberCardId);
        if (not Member.Get(MembershipCard."Member Entry No.")) then
            Member.Init();

        MembershipEntry.SetCurrentKey("Membership Entry No.");
        MembershipEntry.SetFilter("Membership Entry No.", '=%1', MembershipCard."Membership Entry No.");
        MembershipEntry.SetFilter(Context, '=%1', MembershipEntry.Context::NEW);
        if (not MembershipEntry.FindFirst()) then
            MembershipEntry.Init(); // The wallet create timing is before the membership entry is created when in POS. This is a workaround to ensure the wallet asset line is created.

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', ENUM::"NPR WalletLineType"::MEMBERSHIP);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', MembershipCard.SystemId);
        if (not WalletAssetLine.FindFirst()) then begin
            WalletAssetLine.Init();
            WalletAssetLine.TransactionId := GetWalletTransactionId(WalletEntryNo);
            WalletAssetLine.ItemNo := MembershipEntry."Item No.";
            WalletAssetLine.Description := Member."Display Name";
            WalletAssetLine.TransferControlledBy := ENUM::"NPR WalletRole"::Holder;
            WalletAssetLine.Type := ENUM::"NPR WalletLineType"::MEMBERSHIP;
            WalletAssetLine.DocumentNumber := MembershipEntry."Receipt No.";
            if (WalletAssetLine.DocumentNumber = '') then
                WalletAssetLine.DocumentNumber := MembershipEntry."Document No.";

            WalletAssetLine.EntryNo := 0;
            WalletAssetLine.LineTypeSystemId := MembershipCard.SystemId;
            WalletAssetLine.LineTypeReference := MembershipCard."External Card No.";
            WalletAssetLine.Insert();
        end;

        AddAssetToWallet(WalletAssetLine.EntryNo, WalletEntryNo);

    end;

    local procedure AddMembershipCardAssets(WalletEntryNoList: List of [Integer]; var InfoCapture: Record "NPR MM Member Info Capture")
    var
        MembershipCard: Record "NPR MM Member Card";
        WalletEntryNo: Integer;
        WalletIndex: Integer;
    begin
        if (not InfoCapture.FindSet()) then
            exit;

        repeat
            WalletIndex := 0;
            WalletIndex := WalletIndex MOD WalletEntryNoList.Count();
            WalletEntryNoList.Get(WalletIndex + 1, WalletEntryNo);
            WalletIndex += 1;

            MembershipCard.SetCurrentKey("Membership Entry No.", "Member Entry No.");
            MembershipCard.SetFilter("Membership Entry No.", '=%1', InfoCapture."Membership Entry No.");
            MembershipCard.SetFilter("Member Entry No.", '=%1', InfoCapture."Member Entry No");
            if (MembershipCard.FindFirst()) then
                AddMemberCardToWallet(WalletEntryNo, MembershipCard.SystemId);

        until (InfoCapture.Next() = 0);
    end;

    local procedure AddPosSaleHeaderReference(EntryNo: Integer; POSSale: Record "NPR POS Sale")
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        Clear(WalletAssetHeaderRef);
        WalletAssetHeaderRef.WalletHeaderEntryNo := EntryNo;
        WalletAssetHeaderRef.LinkToTableId := Database::"NPR POS Entry"; // Not an error - POS Entry and POS Sale share the same SystemId
        WalletAssetHeaderRef.LinkToSystemId := POSSale.SystemId;
        WalletAssetHeaderRef.LinkToReference := POSSale."Sales Ticket No.";
        WalletAssetHeaderRef.Insert();
    end;

    local procedure AddCustomerHeaderReference(EntryNo: Integer; CustomerNo: Code[20])
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        Customer: Record Customer;
    begin
        if (not Customer.Get(CustomerNo)) then
            exit;

        Clear(WalletAssetHeaderRef);
        WalletAssetHeaderRef.WalletHeaderEntryNo := EntryNo;
        WalletAssetHeaderRef.LinkToTableId := Database::Customer;
        WalletAssetHeaderRef.LinkToSystemId := Customer.SystemId;
        WalletAssetHeaderRef.LinkToReference := CustomerNo;
        WalletAssetHeaderRef.Insert();
    end;

    local procedure AddMemberCardHeaderReference(EntryNo: Integer; MembershipCard: Record "NPR MM Member Card")
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        Clear(WalletAssetHeaderRef);
        WalletAssetHeaderRef.WalletHeaderEntryNo := EntryNo;
        WalletAssetHeaderRef.LinkToTableId := Database::"NPR MM Member Card";
        WalletAssetHeaderRef.LinkToSystemId := MembershipCard.SystemId;
        WalletAssetHeaderRef.LinkToReference := MembershipCard."External Card No.";
        WalletAssetHeaderRef.Insert();
    end;

    local procedure AddWalletHeaderReference(EntryNo: Integer; WalletHolderEntryNo: Integer)
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        Wallet: Record "NPR AttractionWallet";
    begin
        if (not Wallet.Get(WalletHolderEntryNo)) then
            exit;

        Clear(WalletAssetHeaderRef);
        WalletAssetHeaderRef.WalletHeaderEntryNo := EntryNo;
        WalletAssetHeaderRef.LinkToTableId := Database::"NPR AttractionWallet";
        WalletAssetHeaderRef.LinkToSystemId := Wallet.SystemId;
        WalletAssetHeaderRef.LinkToReference := Wallet.ReferenceNumber;
        WalletAssetHeaderRef.Insert();
    end;

    internal procedure AddHeaderReference(WalletEntryNo: Integer; TableId: Integer; SystemId: Guid; Reference: Text[100])
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        WalletAssetHeader: Record "NPR WalletAssetHeader";
        Wallet: Record "NPR AttractionWallet";
    begin

        Wallet.Get(WalletEntryNo);
        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', Wallet.SystemId);
        if (not WalletAssetHeaderRef.FindFirst()) then begin
            GetWalletTransactionId(WalletEntryNo);
            WalletAssetHeaderRef.FindFirst();
            WalletAssetHeader.Get(WalletAssetHeaderRef.WalletHeaderEntryNo);
            AddWalletAsLineAsset(WalletAssetHeader, WalletEntryNo);
        end;

        WalletAssetHeader.Get(WalletAssetHeaderRef.WalletHeaderEntryNo);

        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', TableId);
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', SystemId);
        WalletAssetHeaderRef.SetFilter(LinkToReference, '=%1', Reference);
        WalletAssetHeaderRef.SetFilter(WalletHeaderEntryNo, '=%1', WalletAssetHeader.EntryNo);
        if (not WalletAssetHeaderRef.IsEmpty()) then
            exit;

        Clear(WalletAssetHeaderRef);
        WalletAssetHeaderRef.WalletHeaderEntryNo := WalletAssetHeader.EntryNo;
        WalletAssetHeaderRef.LinkToTableId := TableId;
        WalletAssetHeaderRef.LinkToSystemId := SystemId;
        WalletAssetHeaderRef.LinkToReference := Reference;
        WalletAssetHeaderRef.Insert();
    end;

    internal procedure UpdateEmailAddressOnAllWallets(FromEmail: Text[100]; ToEmail: Text[100])
    var
        WalletAssetHeaderRef, WalletAssetHeaderRefUpdate : Record "NPR WalletAssetHeaderReference";
        NullGuid: Guid;
    begin
#if (BC17 or BC18 or BC19 or BC20 or BC21)
        WalletAssetHeaderRef.LockTable();
#else
        WalletAssetHeaderRef.ReadIsolation := IsolationLevel::UpdLock;
#endif
        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToReference, SupersededBy);
        WalletAssetHeaderRef.SetRange(LinkToTableId, 0);
        WalletAssetHeaderRef.SetRange(LinkToSystemId, NullGuid);
        WalletAssetHeaderRef.SetRange(LinkToReference, FromEmail);
        WalletAssetHeaderRef.SetRange(SupersededBy, 0);
        if (WalletAssetHeaderRef.FindSet()) then
            repeat
                WalletAssetHeaderRefUpdate.Get(WalletAssetHeaderRef.EntryNo);
                WalletAssetHeaderRefUpdate.LinkToReference := ToEmail;
                WalletAssetHeaderRefUpdate.Modify();
            until WalletAssetHeaderRef.Next() = 0;
    end;

    internal procedure CreateNewExternalReference(WalletEntryNo: Integer)
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        Wallet.Get(WalletEntryNo);
        CreateNewExternalReference(Wallet);
    end;

    internal procedure CreateNewExternalReference(Wallet: Record "NPR AttractionWallet")
    var
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
        WalletSequenceNumber: Text[30];
    begin
        WalletSequenceNumber := Format(Wallet."EntryNo", 0, 9);

        WalletExternalReference.Init();
#pragma warning disable AA0139 // PadLeft returns a Text, not a Code[20]
        WalletExternalReference.ExternalReference := GenerateWalletExternalReference(WalletSequenceNumber.PadLeft(10, '0'));
#pragma warning restore AA0139
        WalletExternalReference.WalletEntryNo := Wallet.EntryNo;
        WalletExternalReference.Insert(true);
    end;

    internal procedure SetWalletExternalReference(WalletEntryNo: Integer; ExternalReference: Text[100]; BlockExisting: Boolean): Boolean
    var
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
    begin

        if (WalletExternalReference.Get(ExternalReference)) then
            exit(false);

        if (BlockExisting) then
            BlockAllExternalReferences(WalletEntryNo);

        WalletExternalReference.Init();
        WalletExternalReference.ExternalReference := ExternalReference;
        WalletExternalReference.WalletEntryNo := WalletEntryNo;
        WalletExternalReference.Insert(true);
        exit(true);
    end;

    #region BlockAndExpire
    internal procedure ExpireWallet(WalletEntryNo: Integer)
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        Wallet.Get(WalletEntryNo);
        Wallet.ExpirationDate := CurrentDateTime();
        Wallet.Modify();

        BlockAllExternalReferences(WalletEntryNo);
    end;

    internal procedure BlockAllExternalReferences(WalletEntryNo: Integer)
    var
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
        BlockTime: DateTime;
    begin
#if (BC17 or BC18 or BC19 or BC20 or BC21)
        WalletExternalReference.LockTable();
#else
        WalletExternalReference.ReadIsolation := IsolationLevel::UpdLock;
#endif
        WalletExternalReference.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        WalletExternalReference.SetFilter(BlockedAt, '=%1', 0DT);
        if (not WalletExternalReference.FindSet()) then
            exit;

        BlockTime := CurrentDateTime();
        repeat
            WalletExternalReference.BlockedAt := BlockTime;
            WalletExternalReference.Modify();
        until WalletExternalReference.Next() = 0;
    end;

    internal procedure BlockExternalReference(ExternalReference: Text[100])
    var
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
    begin
#if (BC17 or BC18 or BC19 or BC20 or BC21)
        WalletExternalReference.LockTable();
#else
        WalletExternalReference.ReadIsolation := IsolationLevel::UpdLock;
#endif
        WalletExternalReference.SetFilter(ExternalReference, '=%1', ExternalReference);
        WalletExternalReference.SetFilter(BlockedAt, '=%1', 0DT);
        if (not WalletExternalReference.FindFirst()) then
            exit;
        WalletExternalReference.BlockedAt := CurrentDateTime();
        WalletExternalReference.Modify();
    end;

    internal procedure UnBlockExternalReference(ExternalReference: Text[100])
    var
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
    begin
#if (BC17 or BC18 or BC19 or BC20 or BC21)
        WalletExternalReference.LockTable();
#else
        WalletExternalReference.ReadIsolation := IsolationLevel::UpdLock;
#endif
        WalletExternalReference.SetFilter(ExternalReference, '=%1', ExternalReference);
        WalletExternalReference.SetFilter(BlockedAt, '<>%1', 0DT);
        if (not WalletExternalReference.FindFirst()) then
            exit;
        WalletExternalReference.BlockedAt := 0DT;
        WalletExternalReference.Modify();
    end;

    internal procedure BlockAllAssets(WalletEntryNo: Integer)
    var
        AttractionWallet: Record "NPR AttractionWallet";
        WalletAssetLineRef: Record "NPR WalletAssetLineReference";
        AssetLine: Record "NPR WalletAssetLine";
    begin
        AttractionWallet.Get(WalletEntryNo);
        WalletAssetLineRef.SetCurrentKey(WalletEntryNo);
        WalletAssetLineRef.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        WalletAssetLineRef.SetFilter(SupersededBy, '=%1', 0);
        if (WalletAssetLineRef.FindSet()) then
            repeat
                if (AssetLine.Get(WalletAssetLineRef.WalletAssetLineEntryNo)) then
                    BlockAsset(AssetLine);
            until (WalletAssetLineRef.Next() = 0);
    end;

    internal procedure BlockAsset(AssetLine: Record "NPR WalletAssetLine")
    begin
        case AssetLine.Type of
            AssetLine.Type::TICKET:
                SetTicketBlock(AssetLine.LineTypeSystemId, true);

            AssetLine.Type::COUPON:
                SetCouponBlock(AssetLine.LineTypeSystemId, true);

            AssetLine.Type::MEMBERSHIP:
                SetMemberCardBlock(AssetLine.LineTypeSystemId, true);

            AssetLine.Type::VOUCHER:
                SetVoucherBlock(AssetLine.LineTypeSystemId, true);

            else
                Error('Unknown asset type %1. This is a programming bug', AssetLine.Type);
        end;
    end;

    internal procedure UnBlockAsset(AssetLine: Record "NPR WalletAssetLine")
    begin
        case AssetLine.Type of
            AssetLine.Type::TICKET:
                SetTicketBlock(AssetLine.LineTypeSystemId, false);

            AssetLine.Type::COUPON:
                SetCouponBlock(AssetLine.LineTypeSystemId, false);

            AssetLine.Type::MEMBERSHIP:
                SetMemberCardBlock(AssetLine.LineTypeSystemId, false);

            AssetLine.Type::VOUCHER:
                SetVoucherBlock(AssetLine.LineTypeSystemId, false);

            else
                Error('Unknown asset type %1. This is a programming bug', AssetLine.Type);
        end;
    end;

    /// <summary>The asset's own blocked flag, and nothing else - this is what the Block and UnBlock actions set and
    /// clear. Use IsAssetDead to decide whether an asset is still usable.</summary>
    internal procedure GetAssetBlockState(AssetLine: Record "NPR WalletAssetLine"): Boolean
    var
        Ticket: Record "NPR TM Ticket";
        Coupon: Record "NPR NpDc Coupon";
        MembershipCard: Record "NPR MM Member Card";
        Voucher: Record "NPR NpRv Voucher";
    begin
        Voucher.SetAutoCalcFields(Open);
        Coupon.SetAutoCalcFields(Open);

        case AssetLine.Type of
            AssetLine.Type::TICKET:
                if (Ticket.GetBySystemId(AssetLine.LineTypeSystemId)) then
                    exit(Ticket.Blocked);

            AssetLine.Type::COUPON:
                if (Coupon.GetBySystemId(AssetLine.LineTypeSystemId)) then
                    exit(not Coupon.Open);

            AssetLine.Type::MEMBERSHIP:
                if (MembershipCard.GetBySystemId(AssetLine.LineTypeSystemId)) then
                    exit(MembershipCard.Blocked);

            AssetLine.Type::VOUCHER:
                if (Voucher.GetBySystemId(AssetLine.LineTypeSystemId)) then
                    exit(not Voucher.Open);

            else
                Error('Unknown asset type %1. This is a programming bug', AssetLine.Type);
        end;

        exit(true); // If we cannot find the asset, we consider it blocked to avoid any potential misuse. 
    end;

    internal procedure IsAssetDead(AssetLine: Record "NPR WalletAssetLine"): Boolean
    begin
        exit(IsAssetDead(AssetLine.Type, AssetLine.LineTypeSystemId));
    end;

    internal procedure IsAssetDead(AssetType: Enum "NPR WalletLineType"; AssetSystemId: Guid): Boolean
    var
        Ticket: Record "NPR TM Ticket";
        Coupon: Record "NPR NpDc Coupon";
        MembershipCard: Record "NPR MM Member Card";
        Membership: Record "NPR MM Membership";
        MembershipSetup: Record "NPR MM Membership Setup";
        Member: Record "NPR MM Member";
        Voucher: Record "NPR NpRv Voucher";
        TimeZoneMgt: Codeunit "NPR Time Zone Mgt.";
        LocalDate: Date;
        LocalTime: Time;
    begin
        Voucher.SetAutoCalcFields(Open);
        Coupon.SetAutoCalcFields(Open, "Coupon Issued");

        case AssetType of
            AssetType::TICKET:
                if (Ticket.GetBySystemId(AssetSystemId)) then begin
                    if (Ticket.Blocked) then
                        exit(true);

                    TimeZoneMgt.GetLocalDateTime(CurrentDateTime(), LocalDate, LocalTime);
                    if (Ticket."Valid To Date" <> 0D) then
                        if (Ticket."Valid To Date" < LocalDate) then
                            exit(true);

                    exit(false);
                end;

            AssetType::COUPON:
                if (Coupon.GetBySystemId(AssetSystemId)) then begin
                    // Open is read from the coupon entries, and an unissued coupon has none.
                    if ((Coupon."Coupon Issued") and (not Coupon.Open)) then
                        exit(true);

                    if (Coupon."Ending Date" <> 0DT) then
                        if (Coupon."Ending Date" < CurrentDateTime()) then
                            exit(true);

                    exit(false);
                end;

            AssetType::MEMBERSHIP:
                if (MembershipCard.GetBySystemId(AssetSystemId)) then begin
                    if (MembershipCard.Blocked) then
                        exit(true);

                    Membership.SetBaseLoadFields();
                    if (not Membership.Get(MembershipCard."Membership Entry No.")) then
                        exit(true);

                    if (Membership.Blocked) then
                        exit(true);

                    if (MembershipCard."Member Entry No." <> 0) then begin
                        Member.SetBaseLoadFields();
                        if (not Member.Get(MembershipCard."Member Entry No.")) then
                            exit(true);

                        if (Member.Blocked) then
                            exit(true);
                    end;

                    MembershipSetup.SetBaseLoadFields();
                    if (not MembershipSetup.Get(Membership."Membership Code")) then
                        exit(true);

                    TimeZoneMgt.GetLocalDateTime(CurrentDateTime(), LocalDate, LocalTime);
                    if (MembershipSetup."Card Expire Date Calculation" <> MembershipSetup."Card Expire Date Calculation"::NA) then
                        if (MembershipCard."Valid Until" <> 0D) then
                            if (MembershipCard."Valid Until" < LocalDate) then
                                exit(true);

                    exit(false);
                end;

            AssetType::VOUCHER:
                if (Voucher.GetBySystemId(AssetSystemId)) then begin
                    if (not Voucher.Open) then
                        exit(true);

                    if (Voucher."Ending Date" <> 0DT) then
                        if (Voucher."Ending Date" < CurrentDateTime()) then
                            exit(true);

                    exit(false);
                end;

            // Added for type completeness. Nested wallets are not a thing. But if they were, it would list so user can iterate them
            AssetType::WALLET:
                exit(false);

            else
                Error('Unknown asset type %1. This is a programming bug', AssetType);
        end;

        exit(true); // If we cannot find the asset, we consider it dead to avoid any potential misuse. 
    end;


    local procedure SetTicketBlock(TicketSystemId: Guid; Block: Boolean)
    var
        Ticket: Record "NPR TM Ticket";
        TicketRequestManager: Codeunit "NPR TM Ticket Request Manager";
    begin
        Ticket.GetBySystemId(TicketSystemId);
        Ticket.Blocked := Block;

        if (Ticket.Blocked) then
            Ticket."Blocked Date" := Today
        else
            Ticket."Blocked Date" := 0D;

        Ticket.Modify();

        if (Ticket.Blocked) then
            TicketRequestManager.OnAfterBlockTicketPublisher(Ticket."No.");

        if (not Ticket.Blocked) then
            TicketRequestManager.OnAfterUnblockTicketPublisher(Ticket."No.");
    end;

    local procedure SetMemberCardBlock(MembershipCardSystemId: Guid; Block: Boolean)
    var
        MembershipCard: Record "NPR MM Member Card";
        MembershipManager: Codeunit "NPR MM MembershipMgtInternal";
    begin
        MembershipCard.GetBySystemId(MembershipCardSystemId);
        MembershipManager.BlockMemberCard(MembershipCard."Entry No.", Block);
    end;

    local procedure SetVoucherBlock(VoucherSystemId: Guid; Block: Boolean)
    var
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        Voucher.GetBySystemId(VoucherSystemId);
        VoucherEntry.SetCurrentKey("Voucher No.");
        VoucherEntry.SetFilter("Voucher No.", '=%1', Voucher."No.");
        VoucherEntry.SetFilter("Entry Type", '=%1', VoucherEntry."Entry Type"::"Issue Voucher");
        if (not VoucherEntry.FindFirst()) then
            exit;

        VoucherEntry.Open := (not Block);
        VoucherEntry.Modify();
    end;

    local procedure SetCouponBlock(CouponSystemId: Guid; Block: Boolean)
    var
        Coupon: Record "NPR NpDc Coupon";
        CouponEntry: Record "NPR NpDc Coupon Entry";
    begin
        Coupon.GetBySystemId(CouponSystemId);
        CouponEntry.SetCurrentKey("Coupon No.");
        CouponEntry.SetFilter("Coupon No.", '=%1', Coupon."No.");
        CouponEntry.SetFilter("Entry Type", '=%1', CouponEntry."Entry Type"::"Issue Coupon");
        if (not CouponEntry.FindFirst()) then
            exit;

        CouponEntry.Open := (not Block);
        CouponEntry.Modify();
    end;
    #endregion

    #region Delete

    // DeleteWallet: physically deletes a wallet shell and the artifacts it solely owns. The cascade walks
    // all six wallet tables: AttractionWallet (shell), AttractionWalletExtRef (external references),
    // WalletAssetLineReference (line joins), WalletAssetLine (assets — only the orphans), WalletAssetHeader
    // (transaction header — only when orphaned), WalletAssetHeaderReference (this wallet's self-link to its
    // own header). 
    // Asset lines and the header that are still referenced from other wallets/sources are left intact.
    internal procedure DeleteWallet(WalletEntryNo: Integer)
    var
        Wallet: Record "NPR AttractionWallet";
        HeaderEntryNo: Integer;
        OrphanedAssetLineEntryNos: List of [Integer];
    begin
        if (WalletEntryNo = 0) then
            exit;
        if (not Wallet.Get(WalletEntryNo)) then
            exit;

        HeaderEntryNo := FindWalletAssetHeaderEntryNo(Wallet);
        CollectExclusivelyOwnedAssetLines(WalletEntryNo, OrphanedAssetLineEntryNos);

        DeleteWalletAssetReferences(WalletEntryNo);
        DeleteOrphanedAssetLines(OrphanedAssetLineEntryNos);

        if (HeaderEntryNo <> 0) then begin
            DeleteWalletSelfHeaderReferences(HeaderEntryNo, Wallet.SystemId);
            DeleteAssetHeaderIfOrphaned(HeaderEntryNo);
        end;

        DeleteWalletExternalReferences(WalletEntryNo);

        Wallet.Delete();
    end;

    local procedure DeleteWalletAssetReferences(WalletEntryNo: Integer)
    var
        Ref: Record "NPR WalletAssetLineReference";
        InnerRef: Record "NPR WalletAssetLineReference";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        Ref.SetCurrentKey(WalletEntryNo);
        Ref.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        Ref.SetLoadFields(EntryNo);
        if (Ref.FindSet()) then
            repeat
                EntryNos.Add(Ref.EntryNo);
            until (Ref.Next() = 0);

        foreach EntryNo in EntryNos do
            if (InnerRef.Get(EntryNo)) then
                InnerRef.Delete();
    end;

    local procedure DeleteWalletExternalReferences(WalletEntryNo: Integer)
    var
        ExtRef: Record "NPR AttractionWalletExtRef";
        InnerExtRef: Record "NPR AttractionWalletExtRef";
        ExternalReferences: List of [Text];
        ExternalReference: Text;
    begin
        ExtRef.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        ExtRef.SetLoadFields(ExternalReference);
        if (ExtRef.FindSet()) then
            repeat
                ExternalReferences.Add(ExtRef.ExternalReference);
            until (ExtRef.Next() = 0);

        foreach ExternalReference in ExternalReferences do
            if (InnerExtRef.Get(ExternalReference)) then
                InnerExtRef.Delete();
    end;

    local procedure FindWalletAssetHeaderEntryNo(var Wallet: Record "NPR AttractionWallet"): Integer
    var
        HeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        HeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        HeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        HeaderRef.SetFilter(LinkToSystemId, '=%1', Wallet.SystemId);
        HeaderRef.SetLoadFields(WalletHeaderEntryNo);
        if (HeaderRef.FindFirst()) then
            exit(HeaderRef.WalletHeaderEntryNo);

        exit(0);
    end;

    local procedure CollectExclusivelyOwnedAssetLines(WalletEntryNo: Integer; var AssetLineEntryNos: List of [Integer])
    var
        Ref: Record "NPR WalletAssetLineReference";
        OtherRef: Record "NPR WalletAssetLineReference";
    begin
        Ref.SetCurrentKey(WalletEntryNo);
        Ref.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        Ref.SetLoadFields(WalletAssetLineEntryNo);
        if (not Ref.FindSet()) then
            exit;

        repeat
            OtherRef.Reset();
            OtherRef.SetCurrentKey(WalletAssetLineEntryNo, SupersededBy, WalletEntryNo);
            OtherRef.SetFilter(WalletAssetLineEntryNo, '=%1', Ref.WalletAssetLineEntryNo);
            OtherRef.SetFilter(WalletEntryNo, '<>%1', WalletEntryNo);
            if (OtherRef.IsEmpty()) then
                if (not AssetLineEntryNos.Contains(Ref.WalletAssetLineEntryNo)) then
                    AssetLineEntryNos.Add(Ref.WalletAssetLineEntryNo);
        until (Ref.Next() = 0);
    end;

    local procedure DeleteOrphanedAssetLines(AssetLineEntryNos: List of [Integer])
    var
        Line: Record "NPR WalletAssetLine";
        Ref: Record "NPR WalletAssetLineReference";
        AssetLineEntryNo: Integer;
    begin
        foreach AssetLineEntryNo in AssetLineEntryNos do begin
            // Re-check after the references pass — concurrent writers may have added a reference.
            Ref.Reset();
            Ref.SetCurrentKey(WalletAssetLineEntryNo, SupersededBy, WalletEntryNo);
            Ref.SetFilter(WalletAssetLineEntryNo, '=%1', AssetLineEntryNo);
            if (Ref.IsEmpty()) then
                if (Line.Get(AssetLineEntryNo)) then
                    Line.Delete();
        end;
    end;

    local procedure DeleteWalletSelfHeaderReferences(HeaderEntryNo: Integer; WalletSystemId: Guid)
    var
        Ref: Record "NPR WalletAssetHeaderReference";
        InnerRef: Record "NPR WalletAssetHeaderReference";
        EntryNos: List of [Integer];
        EntryNo: Integer;
    begin
        Ref.SetCurrentKey(LinkToTableId, LinkToSystemId);
        Ref.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        Ref.SetFilter(LinkToSystemId, '=%1', WalletSystemId);
        Ref.SetFilter(WalletHeaderEntryNo, '=%1', HeaderEntryNo);
        Ref.SetLoadFields(EntryNo);
        if (Ref.FindSet()) then
            repeat
                EntryNos.Add(Ref.EntryNo);
            until (Ref.Next() = 0);

        foreach EntryNo in EntryNos do
            if (InnerRef.Get(EntryNo)) then
                InnerRef.Delete();
    end;

    local procedure DeleteAssetHeaderIfOrphaned(HeaderEntryNo: Integer)
    var
        Header: Record "NPR WalletAssetHeader";
        Ref: Record "NPR WalletAssetHeaderReference";
    begin
        // Only nuke the header when nothing else (POS sales, etc.) still references it.
        Ref.SetFilter(WalletHeaderEntryNo, '=%1', HeaderEntryNo);
        if (not Ref.IsEmpty()) then
            exit;

        if (Header.Get(HeaderEntryNo)) then
            Header.Delete();
    end;

    #endregion

    local procedure CreateOwnerWallet(var WalletAssetHeader: Record "NPR WalletAssetHeader"): Integer
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
    begin
        CreateWallet(CreateGuid(), '', '', Wallet, '');

        WalletAssetHeaderRef.Init();
        WalletAssetHeaderRef.WalletHeaderEntryNo := WalletAssetHeader.EntryNo;
        WalletAssetHeaderRef.LinkToTableId := Database::"NPR AttractionWallet";
        WalletAssetHeaderRef.LinkToSystemId := Wallet.SystemId;
        WalletAssetHeaderRef.LinkToReference := Wallet.ReferenceNumber;
        WalletAssetHeaderRef.Insert();

        exit(Wallet.EntryNo);
    end;

    local procedure CreateWallet(var WalletAssetHeader: Record "NPR WalletAssetHeader") WalletEntryNo: Integer
    begin
        if (not CreateWalletAssetHeader(WalletAssetHeader)) then
            exit;

        WalletEntryNo := CreateOwnerWallet(WalletAssetHeader);
    end;

    local procedure CreateWallets(SaleId: Guid; SaleLineNumber: Integer; Quantity: Integer; ItemNo: Code[20]; var WalletEntryNoList: List of [Integer])
    var
        Wallet: Record "NPR AttractionWallet";
        IntermediaryWallet: Record "NPR AttractionWalletSaleHdr";
        IntermediaryWalletLine: Record "NPR AttractionWalletSaleLine";
        WalletEvents: Codeunit "NPR AttractionWalletEvents";
    begin
        if (Quantity <= 0) then
            exit;

        IntermediaryWalletLine.SetCurrentKey(SaleHeaderSystemId, LineNumber);
        IntermediaryWalletLine.SetFilter(SaleHeaderSystemId, '=%1', SaleId);
        IntermediaryWalletLine.SetFilter(LineNumber, '=%1', SaleLineNumber);
        IntermediaryWalletLine.SetFilter(ActionType, '=%1', IntermediaryWalletLine.ActionType::CREATE);
        if (IntermediaryWalletLine.FindSet()) then begin
            repeat
                IntermediaryWallet.Get(IntermediaryWalletLine.SaleHeaderSystemId, IntermediaryWalletLine.WalletNumber);
                if (Wallet.Get(IntermediaryWallet.WalletEntryNo)) then begin
                    WalletEntryNoList.Add(Wallet.EntryNo)
                end else begin
                    WalletEntryNoList.Add(CreateWallet(CreateGuid(), ItemNo, IntermediaryWallet.Name, Wallet, ''));
                    IntermediaryWallet.WalletEntryNo := Wallet.EntryNo;
                    IntermediaryWallet.Modify();

                    WalletEvents.OnAfterCreateWalletFromPOSSaleLine(IntermediaryWalletLine.SaleLineId, Wallet.EntryNo);
                end;
            until (IntermediaryWalletLine.Next() = 0);
        end;
    end;

    internal procedure CreateWallet(WalletSystemId: Guid; ItemNo: Code[20]; Description: Text[100]; var Wallet: Record "NPR AttractionWallet"; ExternalReferenceNumber: Text[100]): Integer
    var
        WalletSequenceNumber: Text[30];
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
    begin
        Wallet.Init();
        Wallet.EntryNo := 0;
        Wallet.OriginatesFromItemNo := ItemNo;
        Wallet.Description := Description;
        Wallet.SystemId := WalletSystemId;
        if (not Wallet.Insert()) then
            error(GetLastErrorText());

        WalletSequenceNumber := Format(Wallet."EntryNo", 0, 9);
#pragma warning disable AA0139 // PadLeft returns a Text, not a Code[20]
        Wallet.ReferenceNumber := GenerateWalletReference(WalletSequenceNumber.PadLeft(10, '0'));
#pragma warning restore AA0139
        Wallet.Modify();

        WalletExternalReference.Init();
#pragma warning disable AA0139 // PadLeft returns a Text, not a Code[20]
        if (ExternalReferenceNumber = '') then
            WalletExternalReference.ExternalReference := GenerateWalletExternalReference(WalletSequenceNumber.PadLeft(10, '0'))
        else
            WalletExternalReference.ExternalReference := ExternalReferenceNumber;
#pragma warning restore AA0139

        WalletExternalReference.WalletEntryNo := Wallet.EntryNo;
        WalletExternalReference.Insert(true);

        exit(Wallet.EntryNo);
    end;

    local procedure AddWalletAsLineAsset(WalletAssetHeader: Record "NPR WalletAssetHeader"; WalletEntryNo: Integer): Integer
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAssetLine: Record "NPR WalletAssetLine";
    begin

        if (not Wallet.Get(WalletEntryNo)) then
            exit;

        WalletAssetLine.Init();
        WalletAssetLine.EntryNo := 0;
        WalletAssetLine.TransactionId := WalletAssetHeader.TransactionId;
        WalletAssetLine.TransferControlledBy := ENUM::"NPR WalletRole"::Holder;
        WalletAssetLine.Type := ENUM::"NPR WalletLineType"::Wallet;
        WalletAssetLine.LineTypeSystemId := Wallet.SystemId;
        WalletAssetLine.LineTypeReference := Wallet.ReferenceNumber;
        WalletAssetLine.Insert();

        exit(WalletAssetLine.EntryNo);
    end;

    internal procedure GetWalletTransactionId(WalletEntryNo: Integer): Guid
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        WalletAssetHeader: Record "NPR WalletAssetHeader";
    begin
        Wallet.Get(WalletEntryNo);

        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', Wallet.SystemId);
        if (not WalletAssetHeaderRef.FindFirst()) then begin
            CreateWalletAssetHeader(WalletAssetHeader);
            AddWalletHeaderReference(WalletAssetHeader.EntryNo, WalletEntryNo);
        end else begin
            WalletAssetHeader.Get(WalletAssetHeaderRef.WalletHeaderEntryNo);
        end;

        exit(WalletAssetHeader.TransactionId);
    end;

    internal procedure GetWalletExternalReferenceNumber(WalletEntryNo: Integer; var _ExternalReferenceNo: Text[100]): Boolean
    var
        WalletExternalReference: Record "NPR AttractionWalletExtRef";
    begin
        WalletExternalReference.SetLoadFields(ExternalReference);
        WalletExternalReference.SetCurrentKey(WalletEntryNo);
        WalletExternalReference.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        WalletExternalReference.SetFilter(BlockedAt, '=%1', 0DT);
        WalletExternalReference.SetFilter(ExpiresAt, '>%1|=%2', CurrentDateTime(), 0DT);
        if (not WalletExternalReference.FindFirst()) then begin
            _ExternalReferenceNo := '';
            exit(false);
        end;

        _ExternalReferenceNo := WalletExternalReference.ExternalReference;
        exit(_ExternalReferenceNo <> '');
    end;

    local procedure AddAssetToWallet(AssetEntryNo: Integer; WalletEntryNo: Integer): Integer
    var
        AttractionWallet: Record "NPR AttractionWallet";
        WalletAssetLineRef, WalletAssetLineRefSuperseded : Record "NPR WalletAssetLineReference";
        WalletAssetLine: Record "NPR WalletAssetLine";
        Superseded: Boolean;
    begin
        if (not WalletAssetLine.Get(AssetEntryNo)) then
            exit;

        if (not AttractionWallet.Get(WalletEntryNo)) then
            exit;

        WalletAssetLineRef.SetCurrentKey(WalletAssetLineEntryNo, SupersededBy);
        WalletAssetLineRefSuperseded.SetFilter(WalletAssetLineEntryNo, '=%1', AssetEntryNo);
        WalletAssetLineRefSuperseded.SetFilter(SupersededBy, '=%1', 0);
        WalletAssetLineRefSuperseded.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        if (not WalletAssetLineRefSuperseded.IsEmpty()) then
            exit; // Asset already added to my wallet

        WalletAssetLineRefSuperseded.SetFilter(WalletEntryNo, '<>%1', WalletEntryNo);
        Superseded := WalletAssetLineRefSuperseded.FindFirst();

        WalletAssetLineRef.EntryNo := 0;
        WalletAssetLineRef.WalletAssetLineEntryNo := WalletAssetLine.EntryNo;
        WalletAssetLineRef.WalletEntryNo := WalletEntryNo;
        WalletAssetLineRef.Insert();

        if (Superseded) then begin
            WalletAssetLineRefSuperseded.SupersededBy := WalletAssetLineRef.EntryNo;
            WalletAssetLineRefSuperseded.Modify();
        end;

        exit(WalletAssetLineRef.EntryNo);
    end;

    local procedure RemoveAssetFromHolderWallets(AssetType: Enum "NPR WalletLineType"; AssetLine: Record "NPR AttractionWalletSaleLine"): Boolean
    var
        IntermediaryWalletHeader: Record "NPR AttractionWalletSaleHdr";
        WalletAssetLine: Record "NPR WalletAssetLine";

    begin
        if (not IntermediaryWalletHeader.Get(AssetLine.SaleHeaderSystemId, AssetLine.WalletNumber)) then
            exit(false);

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', AssetType);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', AssetLine.AssetSystemId);
        if (not WalletAssetLine.FindFirst()) then
            exit(false);

        exit(RemoveAssetFromAllHolderWallets(WalletAssetLine.EntryNo, IntermediaryWalletHeader.WalletEntryNo));
    end;

    local procedure RemoveAssetFromAllHolderWallets(AssetEntryNo: Integer; WalletEntryNo: Integer): Boolean
    var
        AttractionWallet: Record "NPR AttractionWallet";
        WalletAssetLine: Record "NPR WalletAssetLine";
        WalletAssetLineRef: Record "NPR WalletAssetLineReference"; // active ref in this wallet
    begin
        if (not WalletAssetLine.Get(AssetEntryNo)) then
            exit(false);

        if (not AttractionWallet.Get(WalletEntryNo)) then
            exit(false);

        // Find holder reference for this asset and delete them
        WalletAssetLineRef.Reset();
        WalletAssetLineRef.SetCurrentKey(WalletAssetLineEntryNo, SupersededBy);
        WalletAssetLineRef.SetFilter(WalletAssetLineEntryNo, '=%1', AssetEntryNo);
        WalletAssetLineRef.DeleteAll();
        exit(true);
    end;


    local procedure GenerateWalletReference(ReferenceNo: Code[20]): Code[30]
    var
        Setup: Record "NPR WalletAssetSetup";
        TicketManagement: Codeunit "NPR TM Ticket Management";
    begin
        if (not Setup.Get()) then
            Setup.Init();

        if (Setup.ReferencePattern = '') then
            Setup.ReferencePattern := '[S]';

        exit(TicketManagement.GenerateNumberPattern(Setup.ReferencePattern, ReferenceNo));
    end;

    local procedure GenerateWalletExternalReference(ReferenceNo: Code[20]): Text[100]
    var
        Setup: Record "NPR WalletAssetSetup";
        TicketManagement: Codeunit "NPR TM Ticket Management";
    begin
        if (not Setup.Get()) then
            Setup.Init();

        if (Setup.ExtReferencePattern = '') then
            Setup.ExtReferencePattern := '[S][N*1]';

        exit(TicketManagement.GenerateNumberPattern(Setup.ExtReferencePattern, ReferenceNo));
    end;

    local procedure CreateWalletAssetHeader(var WalletAssetHeader: Record "NPR WalletAssetHeader"): boolean
    begin
        if (not IsWalletEnabled()) then
            exit(false);

        WalletAssetHeader.EntryNo := 0;
        WalletAssetHeader.TransactionId := System.CreateGuid();
        exit(WalletAssetHeader.Insert());
    end;

    local procedure PrintWalletsInternal(WalletEntryNoList: List of [Integer]; PrintContext: Enum "NPR WalletPrintType")
    var
        WalletFacade: Codeunit "NPR AttractionWalletFacade";
        Setup: Record "NPR WalletAssetSetup";
        Handled: Boolean;
    begin

        WalletFacade.OnPrint(WalletEntryNoList, PrintContext, Handled);
        if (Handled) then
            exit;

        if (not Setup.Get()) then
            Setup.Init();

        PrintWalletsWorker(WalletEntryNoList, PrintContext, Setup.UpdateAssetPrintedInformation);
    end;

    local procedure PrintWalletsWorker(WalletEntryNoList: List of [Integer]; PrintContext: Enum "NPR WalletPrintType"; CascadeUpdateAssets: Boolean)
    var
        EntryNo: Integer;
    begin
        foreach EntryNo in WalletEntryNoList do begin
            PrintWalletWorker(EntryNo, PrintContext);
            IncrementPrintCount(EntryNo, CascadeUpdateAssets);
        end;
    end;

    internal procedure IncrementPrintCount(WalletEntryNo: Integer; CascadeUpdateAssets: Boolean)
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        if (Wallet.Get(WalletEntryNo)) then begin
            Wallet.PrintCount += 1;
            Wallet.LastPrintAt := CurrentDateTime;
            Wallet.Modify();

            if (CascadeUpdateAssets) then
                UpdateWalletAssetsPrintCount(WalletEntryNo);
        end;
    end;

    local procedure UpdateWalletAssetsPrintCount(WalletEntryNo: Integer)
    var
        WalletAssets: Query "NPR AttractionWalletAssets";
        TicketManagement: Codeunit "NPR TM Ticket Management";
    begin
        WalletAssets.SetFilter(WalletAssets.WalletEntryNo, '=%1', WalletEntryNo);
        WalletAssets.SetFilter(SupersededByEntryNo, '=%1', 0);
        WalletAssets.SetFilter(AssetType, '=%1', WalletAssets.AssetType::TICKET);
        WalletAssets.Open();
        while (WalletAssets.Read()) do
            TicketManagement.IncrementPrintCount(WalletAssets.AssetSystemId);
    end;

    local procedure PrintWalletWorker(WalletEntryNo: Integer; PrintContext: Enum "NPR WalletPrintType")
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        if (not Wallet.Get(WalletEntryNo)) then
            exit;

        Wallet.SetRecFilter();

        case PrintContext of
            ENUM::"NPR WalletPrintType"::END_OF_SALE:
                if (Wallet.PrintCount = 0) then
                    Codeunit.Run(Codeunit::"NPR WalletPrintEndOfSale", Wallet);

            ENUM::"NPR WalletPrintType"::WALLET:
                Codeunit.Run(Codeunit::"NPR WalletPrintEndOfSale", Wallet);

            ENUM::"NPR WalletPrintType"::NONE:
                ; // Do nothing

            else
                Error('This is a programming error. Print context is not set');
        end;

    end;

    internal procedure CalculateWalletListPrice(
        WalletTemplate: Record "NPR NpIa Item AddOn";
        CustomerNo: Code[20];
        ReferenceDate: Date;
        ReferenceTime: Time;
        var WalletPrice: Decimal) PriceCalculated: Boolean
    var
        WalletTemplateLine: Record "NPR NpIa Item AddOn Line";
        Item: Record Item;
        PerUnitExclVat: Decimal;
        PerUnitInclVat: Decimal;
        LineQty: Integer;
    begin
        Clear(WalletPrice);

        if (not WalletTemplate.WalletTemplate) then
            exit(false);

        WalletTemplateLine.SetRange("AddOn No.", WalletTemplate."No.");
        if (WalletTemplateLine.FindSet()) then
            repeat
                if (CalculateAddOnLineUnitPrice(WalletTemplateLine, CustomerNo, ReferenceDate, ReferenceTime, PerUnitExclVat, PerUnitInclVat)) then begin
                    LineQty := WalletTemplateLine.Quantity;
                    if (LineQty < 1) then
                        LineQty := 1;
                    Item.SetLoadFields("Price Includes VAT");
                    Item.Get(WalletTemplateLine."Item No.");
                    if (Item."Price Includes VAT") then
                        WalletPrice += PerUnitInclVat * LineQty
                    else
                        WalletPrice += PerUnitExclVat * LineQty;
                end;
            until (WalletTemplateLine.Next() = 0);

        exit(true);
    end;

    local procedure AdjustForDiscount(WalletTemplateLine: Record "NPR NpIa Item AddOn Line"; PriceIn: Decimal) NewPrice: Decimal
    begin
        if (WalletTemplateLine."Discount %" = 0) then
            NewPrice := PriceIn - WalletTemplateLine.DiscountAmount
        else
            NewPrice := Round(PriceIn * (1 - (WalletTemplateLine."Discount %" / 100)), 0.01);
    end;

    internal procedure CalculateAddOnLineUnitPrice(
        AddOnLine: Record "NPR NpIa Item AddOn Line";
        CustomerNo: Code[20];
        ReferenceDate: Date;
        ReferenceTime: Time;
        var UnitPriceExclVat: Decimal;
        var UnitPriceInclVat: Decimal) PriceCalculated: Boolean
    var
        Item: Record Item;
        TicketDynamicPrice: Codeunit "NPR TM Dynamic Price";
        ItemAddOnMgt: Codeunit "NPR NpIa Item AddOn Mgt.";
        RawPrice: Decimal;
        LineTotal: Decimal;
        UnitPrice: Decimal;
        ErpUnitPrice: Decimal;
        ErpDiscountPct: Decimal;
        ErpUnitPriceIncludesVat: Boolean;
        ErpUnitPriceVatPercentage: Decimal;
        AddOnLineQty: Integer;
    begin
        UnitPriceExclVat := 0;
        UnitPriceInclVat := 0;

        if (AddOnLine.Type <> AddOnLine.Type::Quantity) then
            exit(false);

        if (AddOnLine."Item No." = '') then
            exit(false);

        AddOnLineQty := AddOnLine.Quantity;
        if (AddOnLineQty <= 0) then
            exit(true);

        Item.SetLoadFields("NPR Ticket Type", "Unit Price", "Price Includes VAT", "VAT Prod. Posting Group", "VAT Bus. Posting Gr. (Price)");
        Item.Get(AddOnLine."Item No.");

        if (not ItemAddOnMgt.UsesBasePrice(AddOnLine."Use Unit Price", AddOnLine."Unit Price")) then begin
            // Template override — AddOn line dictates the unit price.
            RawPrice := AddOnLine."Unit Price";
            ErpUnitPriceIncludesVat := Item."Price Includes VAT";
            ErpUnitPriceVatPercentage := GetItemVatPercentage(Item);
        end else begin
            if (Item."NPR Ticket Type" <> '') then begin
                RawPrice := TicketDynamicPrice.CalculatePrice(
                    AddOnLine."Item No.", AddOnLine."Variant Code", CustomerNo, ReferenceDate, ReferenceTime, AddOnLineQty,
                    ErpUnitPrice, ErpDiscountPct, ErpUnitPriceIncludesVat, ErpUnitPriceVatPercentage);
                if (RawPrice = 0) then
                    RawPrice := ErpUnitPrice;
            end else begin
                RawPrice := Item."Unit Price";
                ErpUnitPriceIncludesVat := Item."Price Includes VAT";
                ErpUnitPriceVatPercentage := GetItemVatPercentage(Item);
            end;

            RawPrice := ItemAddOnMgt.GetAddOnUnitPrice(
                AddOnLine."Use Unit Price",
                ItemAddOnMgt.ConvertToVatBasis(AddOnLine."Unit Price", Item."Price Includes VAT", GetItemVatPercentage(Item), ErpUnitPriceIncludesVat),
                RawPrice);
        end;

        LineTotal := AdjustForDiscount(AddOnLine, RawPrice * AddOnLineQty);
        UnitPrice := Round(LineTotal / AddOnLineQty, 0.01);

        if (ErpUnitPriceIncludesVat) then begin
            UnitPriceInclVat := UnitPrice;
            if (ErpUnitPriceVatPercentage <> 0) then
                UnitPriceExclVat := Round(UnitPriceInclVat / (1 + ErpUnitPriceVatPercentage / 100), 0.01)
            else
                UnitPriceExclVat := UnitPriceInclVat;
        end else begin
            UnitPriceExclVat := UnitPrice;
            UnitPriceInclVat := Round(UnitPriceExclVat * (1 + ErpUnitPriceVatPercentage / 100), 0.01);
        end;

        exit(true);
    end;

    local procedure GetItemVatPercentage(Item: Record Item): Decimal
    var
        VATSetup: Record "VAT Posting Setup";
    begin
        if (Item."VAT Bus. Posting Gr. (Price)" = '') then
            exit(0);
        if (VATSetup.Get(Item."VAT Bus. Posting Gr. (Price)", Item."VAT Prod. Posting Group")) then
            exit(VATSetup."VAT %");
        exit(0);
    end;

    internal procedure GetNextPossibleAdmissionScheduleStartDateTime(ItemNo: Code[20]; var SuggestedNextStartDateTime: DateTime)
    var
        Item: Record Item;
        WalletTemplate: Record "NPR NpIa Item AddOn";
        WalletTemplateLine: Record "NPR NpIa Item AddOn Line";
        TicketManagement: Codeunit "NPR TM Ticket Management";
    begin
        Item.Get(ItemNo);
        if (Item."NPR Item AddOn No." = '') then
            exit;

        if (not WalletTemplate.Get(Item."NPR Item AddOn No.")) then
            exit;

        if (not WalletTemplate.WalletTemplate) then
            exit;

        WalletTemplateLine.SetFilter("AddOn No.", '=%1', WalletTemplate."No.");
        if (not WalletTemplateLine.FindSet()) then
            exit;

        repeat
            if (Item.Get(WalletTemplateLine."Item No.")) then
                if (Item."NPR Ticket Type" <> '') then
                    TicketManagement.GetNextPossibleAdmissionScheduleStartDateTime(WalletTemplateLine."Item No.", WalletTemplateLine."Variant Code", SuggestedNextStartDateTime);
        until (WalletTemplateLine.Next() = 0);
    end;

    #region facade implementation
    internal procedure CreateWalletFromFacade(OriginatesFromItemNo: Code[20]; Name: Text[100]; var WalletReferenceNumber: Text[50]) WalletEntryNo: Integer
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        if (not IsWalletEnabled()) then
            exit(0);

        CreateWallet(CreateGuid(), OriginatesFromItemNo, Name, Wallet, '');

        WalletReferenceNumber := Wallet.ReferenceNumber;
        AddHeaderReference(Wallet.EntryNo, Database::"NPR AttractionWallet", Wallet.SystemId, Wallet.ReferenceNumber);

        exit(Wallet.EntryNo);
    end;


    internal procedure CreateWalletFromFacade(OriginatesFromItemNo: Code[20]; Name: Text[100]; var WalletReferenceNumber: Text[50]; ExternalReferenceNumber: Text[100]) WalletEntryNo: Integer
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        if (not IsWalletEnabled()) then
            exit(0);

        CreateWallet(CreateGuid(), OriginatesFromItemNo, Name, Wallet, ExternalReferenceNumber);

        WalletReferenceNumber := Wallet.ReferenceNumber;
        AddHeaderReference(Wallet.EntryNo, Database::"NPR AttractionWallet", Wallet.SystemId, Wallet.ReferenceNumber);

        exit(Wallet.EntryNo);
    end;

    internal procedure GetDesignerTemplate(WalletEntryNo: Integer; var TemplateLabel: Text[80]; var TemplateId: Text[40]): Boolean
    var
        Wallet: Record "NPR AttractionWallet";
        Item: Record Item;
        Setup: Record "NPR WalletAssetSetup";
        WalletTemplate: Record "NPR NpIa Item AddOn";
    begin
        if (not Wallet.Get(WalletEntryNo)) then
            exit(false);

        if (not Setup.Get()) then
            Setup.Init();

        TemplateLabel := Setup.NPDesignerTemplateLabel;
        TemplateId := Setup.NPDesignerTemplateId;

        Item.SetLoadFields("NPR Item AddOn No.");
        if (Wallet.OriginatesFromItemNo <> '') then
            if (not Item.Get(Wallet.OriginatesFromItemNo)) then
                exit(TemplateId <> '');

        if (Item."NPR Item AddOn No." <> '') then
            if (not WalletTemplate.Get(Item."NPR Item AddOn No.")) then
                exit(TemplateId <> '');

        if (WalletTemplate.NPDesignerTemplateId <> '') then begin
            TemplateLabel := WalletTemplate.NPDesignerTemplateLabel;
            TemplateId := WalletTemplate.NPDesignerTemplateId;
        end;

        exit(TemplateId <> '');
    end;

    // returns wallets with an active (non-superseded) reference; does not filter expired/blocked — caller applies validity
    internal procedure GetWalletsHoldingAsset(LineType: Enum "NPR WalletLineType"; AssetSystemId: Guid; var ListOfWallets: List of [Integer]): Boolean
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
        WalletAssetLineReference: Record "NPR WalletAssetLineReference";
    begin
        Clear(ListOfWallets);

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', LineType);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', AssetSystemId);
        if (WalletAssetLine.FindSet()) then begin
            repeat
                WalletAssetLineReference.SetCurrentKey(WalletAssetLineEntryNo, SupersededBy);
                WalletAssetLineReference.SetFilter(WalletAssetLineEntryNo, '=%1', WalletAssetLine.EntryNo);
                WalletAssetLineReference.SetFilter(SupersededBy, '=%1', 0);
                if (WalletAssetLineReference.FindSet()) then begin
                    repeat
                        if (not ListOfWallets.Contains(WalletAssetLineReference.WalletEntryNo)) then
                            ListOfWallets.Add(WalletAssetLineReference.WalletEntryNo);
                    until (WalletAssetLineReference.Next()) = 0;
                end;
            until (WalletAssetLine.Next()) = 0;
        end;

        exit(ListOfWallets.Count() > 0);
    end;

    // Validity is not checked; the caller does that.
    internal procedure GetHolderAssets(LineType: Enum "NPR WalletLineType"; WalletEntryNo: Integer; var ListOfAssetSystemIds: List of [Guid]): Boolean
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
        WalletAssetLineReference: Record "NPR WalletAssetLineReference";
    begin
        Clear(ListOfAssetSystemIds);

        WalletAssetLine.SetLoadFields(Type, LineTypeSystemId);

        WalletAssetLineReference.SetLoadFields(WalletAssetLineEntryNo);
        WalletAssetLineReference.SetCurrentKey(WalletEntryNo, SupersededBy);
        WalletAssetLineReference.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        WalletAssetLineReference.SetFilter(SupersededBy, '=%1', 0);
        if (WalletAssetLineReference.FindSet()) then begin
            repeat
                if (WalletAssetLine.Get(WalletAssetLineReference.WalletAssetLineEntryNo)) then
                    if (WalletAssetLine.Type = LineType) then
                        if (not ListOfAssetSystemIds.Contains(WalletAssetLine.LineTypeSystemId)) then
                            ListOfAssetSystemIds.Add(WalletAssetLine.LineTypeSystemId);
            until (WalletAssetLineReference.Next()) = 0;
        end;

        exit(ListOfAssetSystemIds.Count() > 0);
    end;

    // Unlike GetWalletTransactionId, this never creates the wallet's asset header.
    internal procedure IsAssetOwner(WalletEntryNo: Integer; LineType: Enum "NPR WalletLineType"; AssetSystemId: Guid): Boolean
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        WalletAssetHeader: Record "NPR WalletAssetHeader";
        WalletAssetLine: Record "NPR WalletAssetLine";
    begin
        if (not Wallet.Get(WalletEntryNo)) then
            exit(false);

        WalletAssetHeaderRef.SetLoadFields(WalletHeaderEntryNo);
        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', Wallet.SystemId);
        if (not WalletAssetHeaderRef.FindFirst()) then
            exit(false);

        WalletAssetHeader.SetLoadFields(TransactionId);
        if (not WalletAssetHeader.Get(WalletAssetHeaderRef.WalletHeaderEntryNo)) then
            exit(false);

        WalletAssetLine.SetCurrentKey(Type, LineTypeSystemId);
        WalletAssetLine.SetFilter(Type, '=%1', LineType);
        WalletAssetLine.SetFilter(LineTypeSystemId, '=%1', AssetSystemId);
        WalletAssetLine.SetFilter(TransactionId, '=%1', WalletAssetHeader.TransactionId);
        exit(not WalletAssetLine.IsEmpty());
    end;
    #endregion

    #region Move Assets
    internal procedure IsWalletExpired(Wallet: Record "NPR AttractionWallet"): Boolean
    begin
        exit((Wallet.ExpirationDate <> 0DT) and (Wallet.ExpirationDate < CurrentDateTime()));
    end;

    // Leaves TempAsset on the first asset that cannot be used.
    internal procedure AreAssetsAlive(var TempAsset: Record "NPR WalletAssetLine" temporary): Boolean
    begin
        TempAsset.Reset();
        if (TempAsset.FindSet()) then
            repeat
                if (IsAssetDead(TempAsset.Type, TempAsset.LineTypeSystemId)) then
                    exit(false);
            until (TempAsset.Next() = 0);

        exit(true);
    end;

    // An asset in no wallet yet is added.
    internal procedure MoveAssetsToWallet(WalletEntryNo: Integer; var TempAsset: Record "NPR WalletAssetLine" temporary)
    begin
        TempAsset.Reset();
        if (not TempAsset.FindSet()) then
            exit;

        repeat
            case TempAsset.Type of
                TempAsset.Type::TICKET:
                    AddTicketToWallet(WalletEntryNo, TempAsset.LineTypeSystemId);
                TempAsset.Type::MEMBERSHIP:
                    AddMemberCardToWallet(WalletEntryNo, TempAsset.LineTypeSystemId);
                TempAsset.Type::COUPON:
                    AddCouponToWallet(WalletEntryNo, TempAsset.LineTypeSystemId, '', '');
                TempAsset.Type::VOUCHER:
                    AddVoucherToWallet(WalletEntryNo, TempAsset.LineTypeSystemId, '', '');
            end;
        until (TempAsset.Next() = 0);
    end;

    // Leaves out wallets kept inside the wallet.
    internal procedure GetHolderAssetLines(WalletEntryNo: Integer; var TempAssetLine: Record "NPR WalletAssetLine" temporary)
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
        WalletAssetLineReference: Record "NPR WalletAssetLineReference";
    begin
        WalletAssetLineReference.SetLoadFields(WalletAssetLineEntryNo);
        WalletAssetLineReference.SetCurrentKey(WalletEntryNo, SupersededBy);
        WalletAssetLineReference.SetFilter(WalletEntryNo, '=%1', WalletEntryNo);
        WalletAssetLineReference.SetFilter(SupersededBy, '=%1', 0);
        if (WalletAssetLineReference.FindSet()) then
            repeat
                if (WalletAssetLine.Get(WalletAssetLineReference.WalletAssetLineEntryNo)) then
                    if (WalletAssetLine.Type <> WalletAssetLine.Type::WALLET) then begin
                        TempAssetLine := WalletAssetLine;
                        if (TempAssetLine.Insert()) then;
                    end;
            until (WalletAssetLineReference.Next() = 0);
    end;

    // Includes assets now held by other wallets. Leaves out wallets kept inside the wallet.
    internal procedure GetOwnedAssetLines(WalletEntryNo: Integer; var TempAssetLine: Record "NPR WalletAssetLine" temporary)
    var
        Wallet: Record "NPR AttractionWallet";
        WalletAssetHeader: Record "NPR WalletAssetHeader";
        WalletAssetLine: Record "NPR WalletAssetLine";
        HeaderEntryNo: Integer;
    begin
        if (not Wallet.Get(WalletEntryNo)) then
            exit;

        HeaderEntryNo := FindWalletAssetHeaderEntryNo(Wallet);
        if (HeaderEntryNo = 0) then
            exit;

        WalletAssetHeader.SetLoadFields(TransactionId);
        if (not WalletAssetHeader.Get(HeaderEntryNo)) then
            exit;

        if (IsNullGuid(WalletAssetHeader.TransactionId)) then
            exit;

        WalletAssetLine.SetCurrentKey(TransactionId, Type);
        WalletAssetLine.SetFilter(TransactionId, '=%1', WalletAssetHeader.TransactionId);
        WalletAssetLine.SetFilter(Type, '<>%1', WalletAssetLine.Type::WALLET);
        if (WalletAssetLine.FindSet()) then
            repeat
                TempAssetLine := WalletAssetLine;
                if (TempAssetLine.Insert()) then;
            until (WalletAssetLine.Next() = 0);
    end;

    // Removes the assets from every wallet that has held them.
    internal procedure DeleteAssetLines(var TempAssetLine: Record "NPR WalletAssetLine" temporary)
    var
        WalletAssetLine: Record "NPR WalletAssetLine";
        WalletAssetLineReference: Record "NPR WalletAssetLineReference";
    begin
        TempAssetLine.Reset();
        if (not TempAssetLine.FindSet()) then
            exit;

        repeat
            if (TempAssetLine.EntryNo <> 0) then begin
                WalletAssetLineReference.SetCurrentKey(WalletAssetLineEntryNo, SupersededBy);
                WalletAssetLineReference.SetFilter(WalletAssetLineEntryNo, '=%1', TempAssetLine.EntryNo);
                WalletAssetLineReference.DeleteAll();

                if (WalletAssetLine.Get(TempAssetLine.EntryNo)) then
                    WalletAssetLine.Delete();
            end;
        until (TempAssetLine.Next() = 0);
    end;

    internal procedure OpenMoveAssetsFromError(WalletError: ErrorInfo)
    var
        Wallet: Record "NPR AttractionWallet";
        MoveWalletAssets: Page "NPR WalletAssetMove";
    begin
        if (IsNullGuid(WalletError.SystemId)) then
            exit;

        if (not Wallet.GetBySystemId(WalletError.SystemId)) then
            exit;

        MoveWalletAssets.SetWallet1(Wallet.EntryNo);
        MoveWalletAssets.Run();
    end;

    internal procedure FindAsset(AssetType: Enum "NPR WalletLineType"; IdOrReference: Text; var AssetSystemId: Guid): Boolean
    var
        Ticket: Record "NPR TM Ticket";
        MemberCard: Record "NPR MM Member Card";
        Coupon: Record "NPR NpDc Coupon";
        Voucher: Record "NPR NpRv Voucher";
        IsId: Boolean;
    begin
        IsId := Evaluate(AssetSystemId, IdOrReference);
        case AssetType of
            AssetType::TICKET:
                begin
                    Ticket.SetLoadFields(SystemId);
                    if (IsId) then
                        exit(Ticket.GetBySystemId(AssetSystemId));

                    Ticket.SetCurrentKey("External Ticket No.");
                    Ticket.SetFilter("External Ticket No.", '=%1', CopyStr(IdOrReference, 1, MaxStrLen(Ticket."External Ticket No.")));
                    if (not Ticket.FindFirst()) then
                        exit(false);
                    AssetSystemId := Ticket.SystemId;
                end;
            AssetType::MEMBERSHIP:
                begin
                    MemberCard.SetLoadFields(SystemId);
                    if (IsId) then
                        exit(MemberCard.GetBySystemId(AssetSystemId));

                    // Blocked cards can share their number with the active card.
                    MemberCard.SetCurrentKey("External Card No.");
                    MemberCard.SetFilter("External Card No.", '=%1', CopyStr(IdOrReference, 1, MaxStrLen(MemberCard."External Card No.")));
                    MemberCard.SetFilter(Blocked, '=%1', false);
                    if (not MemberCard.FindFirst()) then begin
                        MemberCard.SetRange(Blocked);
                        if (not MemberCard.FindFirst()) then
                            exit(false);
                    end;
                    AssetSystemId := MemberCard.SystemId;
                end;
            AssetType::COUPON:
                begin
                    Coupon.SetLoadFields(SystemId);
                    if (IsId) then
                        exit(Coupon.GetBySystemId(AssetSystemId));

                    Coupon.SetCurrentKey("Reference No.");
                    Coupon.SetFilter("Reference No.", '=%1', CopyStr(IdOrReference, 1, MaxStrLen(Coupon."Reference No.")));
                    if (not Coupon.FindFirst()) then
                        exit(false);
                    AssetSystemId := Coupon.SystemId;
                end;
            AssetType::VOUCHER:
                begin
                    Voucher.SetLoadFields(SystemId);
                    if (IsId) then
                        exit(Voucher.GetBySystemId(AssetSystemId));

                    Voucher.SetCurrentKey("Reference No.");
                    Voucher.SetFilter("Reference No.", '=%1', CopyStr(IdOrReference, 1, MaxStrLen(Voucher."Reference No.")));
                    if (not Voucher.FindFirst()) then
                        exit(false);
                    AssetSystemId := Voucher.SystemId;
                end;
        end;

        exit(true);
    end;

    internal procedure FindAssetByReference(Reference: Text; var AssetType: Enum "NPR WalletLineType"; var AssetSystemId: Guid): Boolean
    begin
        AssetType := AssetType::TICKET;
        if (FindAsset(AssetType, Reference, AssetSystemId)) then
            exit(true);

        AssetType := AssetType::MEMBERSHIP;
        if (FindAsset(AssetType, Reference, AssetSystemId)) then
            exit(true);

        AssetType := AssetType::COUPON;
        if (FindAsset(AssetType, Reference, AssetSystemId)) then
            exit(true);

        AssetType := AssetType::VOUCHER;
        exit(FindAsset(AssetType, Reference, AssetSystemId));
    end;
    #endregion

    #region Clear Holder
    /// <summary>
    /// Anonymizes one holder in a wallet - the reference naming them and the tickets issued to them, each
    /// followed to its reservation. The wallet has no holder of its own, so the caller names one.
    /// </summary>
    internal procedure ClearWalletReference(WalletEntryNo: Integer; Reference: Text[100]; var AffectedAssets: Dictionary of [Guid, Integer]) AnonymizedReference: Text[100]
    var
        Wallet: Record "NPR AttractionWallet";
        TicketAnonymize: Codeunit "NPR TM Anonymize";
    begin
        Clear(AffectedAssets);
        if (Reference = '') then
            exit('');

        if (not Wallet.Get(WalletEntryNo)) then
            exit('');

        AnonymizedReference := TicketAnonymize.GetAnonymizedAddress(Wallet.ReferenceNumber);

        ClearWalletHeaderReferences(Wallet, Reference, AnonymizedReference, AffectedAssets);
        ClearWalletTicketAssets(WalletEntryNo, Reference, AffectedAssets);
    end;

    internal procedure SetWalletName(WalletEntryNo: Integer; Name: Text[100]; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        Clear(AffectedAssets);
        if (not Wallet.Get(WalletEntryNo)) then
            exit;

        if (Wallet.Description = Name) then
            exit;

        Wallet.Description := Name;
        Wallet.Modify();
        AffectedAssets.Set(Wallet.SystemId, Database::"NPR AttractionWallet");
    end;

    local procedure ClearWalletHeaderReferences(Wallet: Record "NPR AttractionWallet"; Reference: Text[100]; AnonymizedReference: Text[100]; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        WalletAssetHeaderRef: Record "NPR WalletAssetHeaderReference";
        WalletAssetHeaderRefWalk: Record "NPR WalletAssetHeaderReference";
        WalletAssetHeaderRefUpdate: Record "NPR WalletAssetHeaderReference";
        HeaderEntryNos: List of [Integer];
        HeaderEntryNo: Integer;
        NullGuid: Guid;
    begin
        WalletAssetHeaderRef.SetCurrentKey(LinkToTableId, LinkToSystemId);
        WalletAssetHeaderRef.SetFilter(LinkToTableId, '=%1', Database::"NPR AttractionWallet");
        WalletAssetHeaderRef.SetFilter(LinkToSystemId, '=%1', Wallet.SystemId);
        WalletAssetHeaderRef.SetLoadFields(WalletHeaderEntryNo);
        if (WalletAssetHeaderRef.FindSet()) then
            repeat
                if (not HeaderEntryNos.Contains(WalletAssetHeaderRef.WalletHeaderEntryNo)) then
                    HeaderEntryNos.Add(WalletAssetHeaderRef.WalletHeaderEntryNo);
            until (WalletAssetHeaderRef.Next() = 0);

        foreach HeaderEntryNo in HeaderEntryNos do begin
            // A typed reference is a structural link; the free-form slot is where a caller puts an identity.
            WalletAssetHeaderRefWalk.Reset();
            WalletAssetHeaderRefWalk.SetCurrentKey(WalletHeaderEntryNo, SupersededBy, LinkToTableId, LinkToReference);
            WalletAssetHeaderRefWalk.SetLoadFields(LinkToReference);
            WalletAssetHeaderRefWalk.SetFilter(WalletHeaderEntryNo, '=%1', HeaderEntryNo);
            WalletAssetHeaderRefWalk.SetFilter(SupersededBy, '=%1', 0);
            WalletAssetHeaderRefWalk.SetFilter(LinkToTableId, '=%1', 0);
            WalletAssetHeaderRefWalk.SetFilter(LinkToSystemId, '=%1', NullGuid);
            if (WalletAssetHeaderRefWalk.FindSet()) then
                repeat
                    // The reference is part of the key being walked, so the row moves if updated in place.
                    if (LowerCase(WalletAssetHeaderRefWalk.LinkToReference) = LowerCase(Reference)) then
                        if (WalletAssetHeaderRefUpdate.Get(WalletAssetHeaderRefWalk.EntryNo)) then begin
                            WalletAssetHeaderRefUpdate.LinkToReference := AnonymizedReference;
                            WalletAssetHeaderRefUpdate.Modify();
                            AffectedAssets.Set(Wallet.SystemId, Database::"NPR AttractionWallet");
                        end;
                until (WalletAssetHeaderRefWalk.Next() = 0);
        end;
    end;

    // Driving another module's cleaning
    local procedure ClearWalletTicketAssets(WalletEntryNo: Integer; Reference: Text[100]; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        Ticket: Record "NPR TM Ticket";
        ClearedTicket: Record "NPR TM Ticket";
        TicketReservationRequest: Record "NPR TM Ticket Reservation Req.";
        TicketAnonymize: Codeunit "NPR TM Anonymize";
        TicketSystemIds: List of [Guid];
        TicketSystemId: Guid;
        ClearedTickets: List of [Code[20]];
        ClearedTicketNo: Code[20];
    begin
        if (not GetHolderAssets(Enum::"NPR WalletLineType"::TICKET, WalletEntryNo, TicketSystemIds)) then
            exit;

        foreach TicketSystemId in TicketSystemIds do
            if (Ticket.GetBySystemId(TicketSystemId)) then
                if (TicketReservationRequest.Get(Ticket."Ticket Reservation Entry No.")) then
                    // A wallet can hold tickets issued to other people.
                    if (LowerCase(TicketReservationRequest."Notification Address") = LowerCase(Reference)) then begin
                        TicketAnonymize.AnonymizeRequest(TicketReservationRequest, ClearedTickets);
                        // The clear reaches every ticket of that holder, not only the ones in this wallet.
                        foreach ClearedTicketNo in ClearedTickets do
                            if (ClearedTicket.Get(ClearedTicketNo)) then
                                AffectedAssets.Set(ClearedTicket.SystemId, Database::"NPR TM Ticket");
                    end;
    end;
    #endregion

}
