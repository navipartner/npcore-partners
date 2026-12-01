codeunit 6151056 "NPR CMOrderIssuer"
{
    Access = Internal;
    TableNo = "NPR CMOrder";

    trigger OnRun()
    var
        OrderWallet: Record "NPR CMOrderWallet";
        TempOrderWallet: Record "NPR CMOrderWallet" temporary;
    begin
        if (not Rec.Find()) then
            exit;

        if (not (Rec.Status in [Rec.Status::Scheduled, Rec.Status::Processing])) then
            exit;

        OrderWallet.SetFilter(OrderId, '=%1', Rec.OrderId);
        if (OrderWallet.FindSet()) then
            repeat
                TempOrderWallet := OrderWallet;
                TempOrderWallet.Insert();
            until (OrderWallet.Next() = 0);

        IssueForOrder(Rec, TempOrderWallet);
    end;

    #region Internal Facade
    internal procedure ProcessNewOrder(
        Synchronous: Boolean;
        var Order: Record "NPR CMOrder";
        var TempOrderLine: Record "NPR CMOrderLine" temporary;
        var TempOrderComponent: Record "NPR CMOrderComponent" temporary;
        var TempOrderWallet: Record "NPR CMOrderWallet" temporary)
    var
        DuplicateOrderErr: Label 'An order with sellToOrderReference ''%1'' already exists for the given partner.', Comment = '%1 = sellToOrderReference value';
    begin
        if (Order.DocumentNo = '') then
            Order.DocumentNo := GenerateDocumentNo(Order.PartnerId);

        Order.Status := Order.Status::Submitted;
        if (Synchronous) then
            Order.Status := Order.Status::Scheduled;

        Order.ReceivedAt := CurrentDateTime();
        if (not Order.Insert()) then
            Error(DuplicateOrderErr, Order.SellToOrderReference);

        PersistOrderLines(TempOrderLine);
        PersistOrderComponents(TempOrderComponent);
        PersistWalletShells(TempOrderWallet);

        if (Synchronous) then
            IssueForOrder(Order, TempOrderWallet);
    end;

    internal procedure ReplaceOrder(
        Synchronous: Boolean;
        var ExistingOrder: Record "NPR CMOrder";
        var ParsedOrder: Record "NPR CMOrder";
        var TempOrderLine: Record "NPR CMOrderLine" temporary;
        var TempOrderComponent: Record "NPR CMOrderComponent" temporary;
        var TempOrderWallet: Record "NPR CMOrderWallet" temporary)
    var
        InvalidStatusErr: Label 'Order cannot be replaced in status %1.', Comment = '%1 = current order status';
    begin
        if (not (ExistingOrder.Status in [ExistingOrder.Status::Draft, ExistingOrder.Status::Error])) then
            Error(InvalidStatusErr, ExistingOrder.Status);

        DestroyOrderAssets(ExistingOrder);

        ExistingOrder.SellToEmail := ParsedOrder.SellToEmail;
        ExistingOrder.SellToName := ParsedOrder.SellToName;
        ExistingOrder.SellToLanguage := ParsedOrder.SellToLanguage;
        ExistingOrder.PaymentReference := ParsedOrder.PaymentReference;

        ExistingOrder.Status := ExistingOrder.Status::Submitted;
        if (Synchronous) then
            ExistingOrder.Status := ExistingOrder.Status::Scheduled;

        ExistingOrder.Modify();

        PersistOrderLines(TempOrderLine);
        PersistOrderComponents(TempOrderComponent);
        PersistWalletShells(TempOrderWallet);

        if (Synchronous) then
            IssueForOrder(ExistingOrder, TempOrderWallet);
    end;

    internal procedure DeleteOrder(var Order: Record "NPR CMOrder") HeaderDeleted: Boolean
    var
        PriorStatus: Enum "NPR CMOrderStatus";
        InFlightErr: Label 'Order is mid-flight (status %1); retry once it has settled.', Comment = '%1 = current order status';
    begin
        // Block deletion while the order is queued, claimed, or actively being worked on.
        if (Order.Status in [Order.Status::Submitted, Order.Status::Scheduled, Order.Status::Processing]) then
            Error(InFlightErr, Order.Status);

        PriorStatus := Order.Status;
        DestroyOrderAssets(Order);

        if (PriorStatus in [Order.Status::Draft, Order.Status::Error]) then begin
            Order.Delete();
            exit(true);
        end;
        exit(false);
    end;

    internal procedure ConfirmOrder(var Order: Record "NPR CMOrder")
    var
        TicketIssuer: Codeunit "NPR CMTicketIssuer";
        CouponIssuer: Codeunit "NPR CMCouponIssuer";
        Distribution: Codeunit "NPR CMOrderDistribution";
        TourBookingMgt: Codeunit "NPR CMTourBookingMgt";
        SalesHeader: Record "Sales Header";
    begin
        if (Order.PaymentReference = '') then
            exit;

        TicketIssuer.ConfirmTickets(Order);
        CouponIssuer.ConfirmCoupons(Order);

        Order.Status := Order.Status::Issued;
        Order.Modify();

        if (Order.PaymentOption = Order.PaymentOption::Invoice) then
            TourBookingMgt.CreateSalesInvoice(Order, SalesHeader);

        BuildManifestForOrder(Order);
        Distribution.QueueWalletNotification(Order);

        Commit();
    end;

    internal procedure DestroyOrderAssets(var Order: Record "NPR CMOrder")
    begin
        ReleaseOrderAssets(Order);
        DeleteOrderComponents(Order.OrderId);
        DeleteOrderLines(Order.OrderId);

        Order.StatusMessage := '';
        Order.Status := Order.Status::Cancelled;
        Order.Modify();
    end;


    internal procedure ReleaseOrderAssets(var Order: Record "NPR CMOrder")
    var
        TempOrderAsset: Record "NPR WalletAssetLine" temporary;
        TicketIssuer: Codeunit "NPR CMTicketIssuer";
        CouponIssuer: Codeunit "NPR CMCouponIssuer";
        WalletFacade: Codeunit "NPR AttractionWallet";
        NPDesignerFacade: Codeunit "NPR NPDesignerManifestFacade";
        Distribution: Codeunit "NPR CMOrderDistribution";
        WalletEntryNos: List of [Integer];
        CouponSystemIds: List of [Guid];
        WalletEntryNo: Integer;
    begin
        CollectWallets(Order, WalletEntryNos);
        CollectOrderAssets(Order, WalletEntryNos, TempOrderAsset);
        ValidateWalletsHoldOnlyOrderAssets(Order, WalletEntryNos, TempOrderAsset);

        if (not IsNullGuid(Order.ManifestId)) then
            NPDesignerFacade.DeleteManifest(Order.ManifestId);

        CouponIssuer.CollectCouponSystemIdsForOrder(Order, CouponSystemIds);

        TicketIssuer.DeleteTicketImportJob(Order.JobId);

        WalletFacade.DeleteAssetLines(TempOrderAsset);
        foreach WalletEntryNo in WalletEntryNos do
            WalletFacade.DeleteWallet(WalletEntryNo);

        CouponIssuer.DeleteCoupons(CouponSystemIds);

        DeleteOrderWallets(Order.OrderId);

        Distribution.DeleteUnsentNotifications(Order);

        Order.JobId := '';
        Clear(Order.ManifestId);
        Order.ManifestUrl := '';
    end;

    #endregion

    // Helpers for the facade methods above and the page actions below
    local procedure IssueForOrder(var Order: Record "NPR CMOrder"; var TempOrderWallet: Record "NPR CMOrderWallet" temporary)
    var
        TicketIssuer: Codeunit "NPR CMTicketIssuer";
        Distribution: Codeunit "NPR CMOrderDistribution";
        TicketImportJobId: Code[40];
        TempImportHeader: Record "NPR TM ImportTicketHeader" temporary;
        TempImportLine: Record "NPR TM ImportTicketLine" temporary;
        FailureMessage: Text;
    begin
        Order.Status := Order.Status::Processing;
        Order.StatusMessage := '';
        Order.Modify();
        Commit();

        if (Order.JobId = '') then begin
            TicketIssuer.ReshapeToTicketImport(Order, TicketImportJobId, TempImportHeader, TempImportLine, TempOrderWallet);
            Commit();

            if (not TicketIssuer.RunTicketImport(TicketImportJobId, TempImportHeader, TempImportLine, FailureMessage)) then
                Error(FailureMessage);

            Order.JobId := TicketImportJobId;
            Order.Modify();
            Commit();
        end;

        WrapAssetsIntoWallets(Order, TempOrderWallet);

        if (Order.PaymentReference = '') then begin
            Order.Status := Order.Status::Draft;
            Order.Modify();
            Distribution.QueueOrderConfirmation(Order);
            Commit();
        end else
            ConfirmOrder(Order);
    end;

    local procedure WrapAssetsIntoWallets(var Order: Record "NPR CMOrder"; var TempOrderWallet: Record "NPR CMOrderWallet" temporary)
    var
        TicketIssuer: Codeunit "NPR CMTicketIssuer";
        CouponIssuer: Codeunit "NPR CMCouponIssuer";
        OrderLine: Record "NPR CMOrderLine";
        OrderWallet: Record "NPR CMOrderWallet";
        WalletFacade: Codeunit "NPR AttractionWallet";
        WalletEntryNo: Integer;
        WalletReferenceNumber: Text[50];
        WalletName: Text[100];
    begin
        TempOrderWallet.Reset();
        if (not TempOrderWallet.FindSet()) then
            exit;

        OrderWallet.SetFilter(OrderId, '=%1', Order.OrderId);
        OrderWallet.DeleteAll();

        repeat
            OrderLine.Get(TempOrderWallet.OrderId, TempOrderWallet.LineNo);

            WalletName := TempOrderWallet.WalletName;
            if (WalletName = '') then
                WalletName := DeriveDefaultWalletName(OrderLine);

            WalletEntryNo := WalletFacade.CreateWalletFromFacade(
                OrderLine.ItemNo,
                WalletName,
                WalletReferenceNumber,
                TempOrderWallet.ExternalReferenceNumber);

            TicketIssuer.AttachTicketsToWallet(Order.JobId, WalletEntryNo, OrderLine.LineNo, TempOrderWallet.SeqNo);
            CouponIssuer.IssueAndAttachCouponsForWallet(WalletEntryNo, Order, OrderLine, TempOrderWallet);

            OrderWallet.Init();
            OrderWallet.OrderId := TempOrderWallet.OrderId;
            OrderWallet.LineNo := TempOrderWallet.LineNo;
            OrderWallet.SeqNo := TempOrderWallet.SeqNo;
            OrderWallet.WalletEntryNo := WalletEntryNo;
            OrderWallet.WalletName := WalletName;
            WalletFacade.GetWalletExternalReferenceNumber(WalletEntryNo, OrderWallet.ExternalReferenceNumber);
            OrderWallet.UnitPriceExclVat := TempOrderWallet.UnitPriceExclVat;
            OrderWallet.UnitPriceInclVat := TempOrderWallet.UnitPriceInclVat;
            OrderWallet.CurrencyCode := TempOrderWallet.CurrencyCode;
            OrderWallet.IssuedAt := CurrentDateTime();
            OrderWallet.Insert();
        until (TempOrderWallet.Next() = 0);
    end;


    local procedure PersistWalletShells(var TempOrderWallet: Record "NPR CMOrderWallet" temporary)
    var
        OrderWallet: Record "NPR CMOrderWallet";
    begin
        TempOrderWallet.Reset();
        if (not TempOrderWallet.FindSet()) then
            exit;
        repeat
            OrderWallet := TempOrderWallet;
            OrderWallet.WalletEntryNo := 0;
            OrderWallet.Insert();
        until (TempOrderWallet.Next() = 0);
    end;

    local procedure PersistOrderLines(var TempOrderLine: Record "NPR CMOrderLine" temporary)
    var
        OrderLine: Record "NPR CMOrderLine";
    begin
        TempOrderLine.Reset();
        if (not TempOrderLine.FindSet()) then
            exit;
        repeat
            OrderLine := TempOrderLine;
            OrderLine.Insert();
        until (TempOrderLine.Next() = 0);
    end;

    local procedure PersistOrderComponents(var TempOrderComponent: Record "NPR CMOrderComponent" temporary)
    var
        OrderComponent: Record "NPR CMOrderComponent";
    begin
        TempOrderComponent.Reset();
        if (not TempOrderComponent.FindSet()) then
            exit;
        repeat
            OrderComponent := TempOrderComponent;
            OrderComponent.Insert();
        until (TempOrderComponent.Next() = 0);
    end;

    local procedure DeriveDefaultWalletName(var OrderLine: Record "NPR CMOrderLine"): Text[100]
    var
        Item: Record Item;
    begin
        Item.SetLoadFields(Description);
        if (Item.Get(OrderLine.ItemNo)) then
            exit(CopyStr(Item.Description, 1, 100));
        exit(CopyStr(OrderLine.ItemNo, 1, 100));
    end;

    local procedure BuildManifestForOrder(var Order: Record "NPR CMOrder")
    var
        PartnerSetup: Record "NPR CMPartnerSetup";
        OrderWallet: Record "NPR CMOrderWallet";
        Wallet: Record "NPR AttractionWallet";
        NPDesignerFacade: Codeunit "NPR NPDesignerManifestFacade";
        WalletAssets: Dictionary of [Guid, Text[100]];
        NotInsertedAssets: List of [Guid];
        ManifestId: Guid;
        ManifestUrl: Text[250];
        TemplateId: Text[40];
    begin

        if (not PartnerSetup.Get(Order.PartnerId)) then
            exit;

        TemplateId := PartnerSetup.GetDesignLayoutId();
        if (TemplateId = '') then
            exit;

        OrderWallet.SetFilter(OrderId, '=%1', Order.OrderId);
        if (not OrderWallet.FindSet()) then
            exit;

        repeat
            if ((OrderWallet.WalletEntryNo <> 0) and Wallet.Get(OrderWallet.WalletEntryNo)) then
                if (not WalletAssets.ContainsKey(Wallet.SystemId)) then
                    WalletAssets.Add(Wallet.SystemId, CopyStr(Wallet.ReferenceNumber, 1, 100));
        until (OrderWallet.Next() = 0);

        if (WalletAssets.Count() = 0) then
            exit;

        ManifestId := NPDesignerFacade.CreateManifest(TemplateId, Order.SellToLanguage, true);
        if (IsNullGuid(ManifestId)) then
            exit;

        NPDesignerFacade.AddAssetToManifest(ManifestId, Database::"NPR AttractionWallet", WalletAssets, TemplateId, NotInsertedAssets);
        NPDesignerFacade.GetManifestUrl(ManifestId, ManifestUrl);

        Order.ManifestId := ManifestId;
        Order.ManifestUrl := ManifestUrl;
        Order.Modify();

        OrderWallet.Reset();
        OrderWallet.SetFilter(OrderId, '=%1', Order.OrderId);
        if (OrderWallet.FindSet()) then
            repeat
                if ((OrderWallet.WalletEntryNo <> 0) and Wallet.Get(OrderWallet.WalletEntryNo)) then begin
                    OrderWallet.ManifestId := NPDesignerFacade.CreateManifest(TemplateId, Order.SellToLanguage, false);
                    NPDesignerFacade.AddAssetToManifest(OrderWallet.ManifestId, Database::"NPR AttractionWallet", Wallet.SystemId, OrderWallet.ExternalReferenceNumber, TemplateId);
                    NPDesignerFacade.GetManifestUrl(OrderWallet.ManifestId, OrderWallet.ManifestUrl);
                    OrderWallet.Modify();
                end;
            until (OrderWallet.Next() = 0);
    end;

    local procedure CollectWallets(var Order: Record "NPR CMOrder"; var WalletEntryNos: List of [Integer])
    var
        OrderWallet: Record "NPR CMOrderWallet";
    begin
        OrderWallet.SetFilter(OrderId, '=%1', Order.OrderId);
        OrderWallet.SetLoadFields(WalletEntryNo);
        if (not OrderWallet.FindSet()) then
            exit;

        repeat
            if ((OrderWallet.WalletEntryNo <> 0) and (not WalletEntryNos.Contains(OrderWallet.WalletEntryNo))) then
                WalletEntryNos.Add(OrderWallet.WalletEntryNo);
        until (OrderWallet.Next() = 0);
    end;

    // What the booking sold, whichever wallet holds it. Its wallets also own any loose asset scanned into them.
    local procedure CollectOrderAssets(var Order: Record "NPR CMOrder"; WalletEntryNos: List of [Integer]; var TempOrderAsset: Record "NPR WalletAssetLine" temporary)
    var
        WalletAgent: Codeunit "NPR AttractionWallet";
        WalletEntryNo: Integer;
    begin
        foreach WalletEntryNo in WalletEntryNos do
            WalletAgent.GetOwnedAssetLines(WalletEntryNo, TempOrderAsset);

        TempOrderAsset.SetFilter(DocumentNumber, '<>%1', Order.DocumentNo);
        TempOrderAsset.DeleteAll();
        TempOrderAsset.Reset();
    end;

    // Deleting the wallets would leave a usable asset from another sale in no wallet; a person must decide where it goes.
    local procedure ValidateWalletsHoldOnlyOrderAssets(var Order: Record "NPR CMOrder"; WalletEntryNos: List of [Integer]; var TempOrderAsset: Record "NPR WalletAssetLine" temporary)
    var
        Wallet: Record "NPR AttractionWallet";
        TempHeldAsset: Record "NPR WalletAssetLine" temporary;
        WalletAgent: Codeunit "NPR AttractionWallet";
        ForeignAssetError: ErrorInfo;
        WalletEntryNo: Integer;
        ForeignAssetErr: Label 'Wallet %1 holds %2 %3, which did not come from booking %4.', Comment = '%1 = wallet reference number, %2 = asset type, %3 = asset reference number, %4 = booking reference';
        MoveAssetsLbl: Label 'Move Assets';
    begin
        foreach WalletEntryNo in WalletEntryNos do begin
            TempHeldAsset.Reset();
            TempHeldAsset.DeleteAll();
            WalletAgent.GetHolderAssetLines(WalletEntryNo, TempHeldAsset);
            if (TempHeldAsset.FindSet()) then
                repeat
                    if (not TempOrderAsset.Get(TempHeldAsset.EntryNo)) then
                        if (not WalletAgent.IsAssetDead(TempHeldAsset.Type, TempHeldAsset.LineTypeSystemId)) then begin
                            Wallet.SetLoadFields(ReferenceNumber);
                            if (Wallet.Get(WalletEntryNo)) then;
                            ForeignAssetError := ErrorInfo.Create(StrSubstNo(ForeignAssetErr, Wallet.ReferenceNumber, TempHeldAsset.Type, TempHeldAsset.LineTypeReference, Order.DocumentNo));
                            ForeignAssetError.SystemId := Wallet.SystemId;
                            ForeignAssetError.AddAction(MoveAssetsLbl, Codeunit::"NPR AttractionWallet", 'OpenMoveAssetsFromError');
                            Error(ForeignAssetError);
                        end;
                until (TempHeldAsset.Next() = 0);
        end;
    end;

    local procedure DeleteOrderWallets(OrderId: Guid)
    var
        OrderWallet: Record "NPR CMOrderWallet";
        InnerWallet: Record "NPR CMOrderWallet";
        TempKeys: Record "NPR CMOrderWallet" temporary;
        NpDesignerFacade: Codeunit "NPR NPDesignerManifestFacade";
    begin
        OrderWallet.SetFilter(OrderId, '=%1', OrderId);
        OrderWallet.SetLoadFields(OrderId, LineNo, SeqNo);
        if (OrderWallet.FindSet()) then
            repeat
                TempKeys := OrderWallet;
                TempKeys.Insert();
            until (OrderWallet.Next() = 0);

        TempKeys.Reset();
        if (TempKeys.FindSet()) then
            repeat
                if (InnerWallet.Get(TempKeys.OrderId, TempKeys.LineNo, TempKeys.SeqNo)) then begin
                    if (not IsNullGuid(InnerWallet.ManifestId)) then
                        NPDesignerFacade.DeleteManifest(InnerWallet.ManifestId);
                    InnerWallet.Delete(true);
                end;
            until (TempKeys.Next() = 0);
    end;

    local procedure DeleteOrderComponents(OrderId: Guid)
    var
        Component: Record "NPR CMOrderComponent";
        InnerComponent: Record "NPR CMOrderComponent";
        TempKeys: Record "NPR CMOrderComponent" temporary;
    begin
        Component.SetFilter(OrderId, '=%1', OrderId);
        Component.SetLoadFields(OrderId, LineNo, ComponentNo);
        if (Component.FindSet()) then
            repeat
                TempKeys := Component;
                TempKeys.Insert();
            until (Component.Next() = 0);

        TempKeys.Reset();
        if (TempKeys.FindSet()) then
            repeat
                if (InnerComponent.Get(TempKeys.OrderId, TempKeys.LineNo, TempKeys.ComponentNo)) then
                    InnerComponent.Delete(true);
            until (TempKeys.Next() = 0);
    end;

    local procedure DeleteOrderLines(OrderId: Guid)
    var
        Line: Record "NPR CMOrderLine";
        InnerLine: Record "NPR CMOrderLine";
        LineNos: List of [Integer];
        LineNo: Integer;
    begin
        Line.SetFilter(OrderId, '=%1', OrderId);
        Line.SetLoadFields(LineNo);
        if (Line.FindSet()) then
            repeat
                LineNos.Add(Line.LineNo);
            until (Line.Next() = 0);

        foreach LineNo in LineNos do
            if (InnerLine.Get(OrderId, LineNo)) then
                InnerLine.Delete(true);
    end;

    internal procedure GenerateDocumentNo(PartnerId: Guid): Code[20]
    var
        PartnerSetup: Record "NPR CMPartnerSetup";
    begin
        if (PartnerSetup.Get(PartnerId) and (PartnerSetup.DocumentNoSeries <> '')) then
            exit(GetNextNoFromSeries(PartnerSetup.DocumentNoSeries));
        exit(GenerateDefaultDocumentNo());
    end;

    local procedure GenerateDefaultDocumentNo(): Code[20]
    var
        Suffix: Text[4];
    begin
        // 4 hex chars off a fresh Guid = 16 bits of crypto-random; independent across calls
        // (kernel-RNG, not time-seeded), so within-tick bursts don't collide. Same Guid-to-hex
        // pattern as NewJobId in CMTicketIssuer.
        Suffix := CopyStr(UpperCase(DelChr(Format(CreateGuid()), '=', '{}-')), 1, 4);
        exit(CopyStr('CM-' + Format(CurrentDateTime(), 0, '<Year,2><Month,2><Day,2><Hours24,2><Minutes,2><Seconds,2>') + '-' + Suffix, 1, 20));
    end;

#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23)
    local procedure GetNextNoFromSeries(NoSeries: Code[20]) Number: Code[20]
    var
        NoSeriesMgt: Codeunit "No. Series";
    begin
        Number := NoSeriesMgt.GetNextNo(NoSeries);
    end;
#ELSE
    local procedure GetNextNoFromSeries(NoSeries: Code[20]) Number: Code[20]
    var
        NoSeriesMgt: Codeunit NoSeriesManagement;
    begin
        NoSeriesMgt.InitSeries(NoSeries, '', Today(), Number, NoSeries);
    end;
#ENDIF

    #region Clear Holder
    internal procedure AnonymizeOrder(OrderParam: Record "NPR CMOrder"; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        Order: Record "NPR CMOrder";
        OrderLine: Record "NPR CMOrderLine";
        TicketAnonymize: Codeunit "NPR TM Anonymize";
        Distribution: Codeunit "NPR CMOrderDistribution";
        ClearedTickets: List of [Code[20]];
        AnonymizedReference: Text[100];
        SellToAddress: Text[100];
        HolderAddresses: Dictionary of [Integer, Text[100]];
        LastVisitDate: Date;
        ClearableFrom: Date;
        HasChanges: Boolean;
        OrderNotFinal: Label 'Personal data can only be removed from an order with status %1 or %2. Order ''%3'' has status %4.', Comment = '%1 = Issued status caption, %2 = Cancelled status caption, %3 = sell-to order reference, %4 = the order''s current status caption';
        RetentionNotOver: Label 'The personal data of order ''%1'' can be removed from %2, six months after its last visit on %3.', Comment = '%1 = sell-to order reference, %2 = the first date the personal data can be removed, %3 = the last visit date';
    begin
        Clear(AffectedAssets);
        if (not Order.Get(OrderParam.OrderId)) then
            exit;

        // An order that can still be processed would issue its tickets to the pseudonym.
        if (not (Order.Status in [Order.Status::Issued, Order.Status::Cancelled])) then
            Error(OrderNotFinal, Format(Order.Status::Issued), Format(Order.Status::Cancelled), Order.SellToOrderReference, Format(Order.Status));

        // The order is still needed for the visit, and after it for reporting.
        LastVisitDate := GetMaxVisitDate(Order);
        if (LastVisitDate <> 0D) then begin
            ClearableFrom := CalcDate('<6M>', LastVisitDate);
            if (Today() < ClearableFrom) then
                Error(RetentionNotOver, Order.SellToOrderReference, ClearableFrom, LastVisitDate);
        end;

        AnonymizedReference := TicketAnonymize.GetAnonymizedAddress(Order.DocumentNo);
        SellToAddress := Order.SellToEmail;

        if (not (Order.SellToEmail in ['', AnonymizedReference])) then begin
            Order.SellToEmail := AnonymizedReference;
            HasChanges := true;
        end;

        if (Order.SellToName <> '') then begin
            Order.SellToName := '';
            HasChanges := true;
        end;

        if (HasChanges) then begin
            Order.Modify();
            AffectedAssets.Set(Order.SystemId, Database::"NPR CMOrder");
        end;

        OrderLine.SetFilter(OrderId, '=%1', Order.OrderId);
        if (OrderLine.FindSet(true)) then
            repeat
                HasChanges := false;
                AddHolderAddress(HolderAddresses, OrderLine, SellToAddress, AnonymizedReference);

                if (not (OrderLine.NotificationAddress in ['', AnonymizedReference])) then begin
                    OrderLine.NotificationAddress := AnonymizedReference;
                    HasChanges := true;
                end;

                if (OrderLine.Name <> '') then begin
                    OrderLine.Name := '';
                    HasChanges := true;
                end;

                if (HasChanges) then begin
                    OrderLine.Modify();
                    AffectedAssets.Set(OrderLine.SystemId, Database::"NPR CMOrderLine");
                end;
            until (OrderLine.Next() = 0);

        ClearOrderWallets(Order, HolderAddresses, AffectedAssets);
        Distribution.AnonymizeNotifications(Order, AnonymizedReference, AffectedAssets);

        if (TicketAnonymize.Anonymize(GetOrderToken(Order), ClearedTickets) <> '') then
            ReportClearedTickets(ClearedTickets, AffectedAssets);
    end;

    // Driving another module's cleaning of the order's wallets, since the wallet module owns the wallet and its assets.
    local procedure ClearOrderWallets(Order: Record "NPR CMOrder"; HolderAddresses: Dictionary of [Integer, Text[100]]; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        OrderWallet: Record "NPR CMOrderWallet";
        WalletManagement: Codeunit "NPR AttractionWallet";
        WalletAssets: Dictionary of [Guid, Integer];
    begin
        OrderWallet.SetFilter(OrderId, '=%1', Order.OrderId);
        if (not OrderWallet.FindSet(true)) then
            exit;

        repeat
            ClearOrderWalletName(OrderWallet, AffectedAssets);

            if (OrderWallet.WalletEntryNo <> 0) then
                if (HolderAddresses.ContainsKey(OrderWallet.LineNo)) then begin
                    WalletManagement.ClearWalletReference(OrderWallet.WalletEntryNo, HolderAddresses.Get(OrderWallet.LineNo), WalletAssets);
                    MergeAffectedAssets(WalletAssets, AffectedAssets);
                end;
        until (OrderWallet.Next() = 0);
    end;

    // A wallet can be named after its holder, so it gets the name it would have had without one.
    local procedure ClearOrderWalletName(var OrderWallet: Record "NPR CMOrderWallet"; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        OrderLine: Record "NPR CMOrderLine";
        WalletManagement: Codeunit "NPR AttractionWallet";
        WalletAssets: Dictionary of [Guid, Integer];
        DefaultName: Text[100];
    begin
        if (not OrderLine.Get(OrderWallet.OrderId, OrderWallet.LineNo)) then
            exit;

        DefaultName := DeriveDefaultWalletName(OrderLine);

        if (OrderWallet.WalletEntryNo <> 0) then begin
            WalletManagement.SetWalletName(OrderWallet.WalletEntryNo, DefaultName, WalletAssets);
            MergeAffectedAssets(WalletAssets, AffectedAssets);
        end;

        if (OrderWallet.WalletName in ['', DefaultName]) then
            exit;

        OrderWallet.WalletName := DefaultName;
        OrderWallet.Modify();
        AffectedAssets.Set(OrderWallet.SystemId, Database::"NPR CMOrderWallet");
    end;

    local procedure AddHolderAddress(var HolderAddresses: Dictionary of [Integer, Text[100]]; OrderLine: Record "NPR CMOrderLine"; SellToAddress: Text[100]; AnonymizedReference: Text[100])
    var
        Address: Text[100];
    begin
        Address := OrderLine.NotificationAddress;
        if (Address = '') then
            Address := SellToAddress;

        if (Address in ['', AnonymizedReference]) then
            exit;

        HolderAddresses.Set(OrderLine.LineNo, Address);
    end;

    local procedure GetMaxVisitDate(Order: Record "NPR CMOrder") MaxVisitDate: Date
    var
        OrderLine: Record "NPR CMOrderLine";
    begin
        OrderLine.SetFilter(OrderId, '=%1', Order.OrderId);
        OrderLine.SetLoadFields(VisitDate);
        if (OrderLine.FindSet()) then
            repeat
                if (OrderLine.VisitDate > MaxVisitDate) then
                    MaxVisitDate := OrderLine.VisitDate;
            until (OrderLine.Next() = 0);
    end;

    local procedure ReportClearedTickets(ClearedTickets: List of [Code[20]]; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        ClearedTicket: Record "NPR TM Ticket";
        ClearedTicketNo: Code[20];
    begin
        foreach ClearedTicketNo in ClearedTickets do
            if (ClearedTicket.Get(ClearedTicketNo)) then
                AffectedAssets.Set(ClearedTicket.SystemId, Database::"NPR TM Ticket");
    end;

    internal procedure MergeAffectedAssets(SourceAssets: Dictionary of [Guid, Integer]; var AffectedAssets: Dictionary of [Guid, Integer])
    var
        AssetSystemId: Guid;
    begin
        foreach AssetSystemId in SourceAssets.Keys() do
            AffectedAssets.Set(AssetSystemId, SourceAssets.Get(AssetSystemId));
    end;

    local procedure GetOrderToken(Order: Record "NPR CMOrder"): Text[100]
    var
        ImportHeader: Record "NPR TM ImportTicketHeader";
    begin
        if (Order.JobId = '') then
            exit('');

        ImportHeader.SetLoadFields(TicketRequestToken);
        if (not ImportHeader.Get(Order.DocumentNo, Order.JobId)) then
            exit('');

        exit(ImportHeader.TicketRequestToken);
    end;

    #endregion

}
