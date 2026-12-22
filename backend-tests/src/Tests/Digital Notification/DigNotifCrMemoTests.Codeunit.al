codeunit 85726 "NPR DigNotif Cr. Memo Tests"
{
    // [FEATURE] Digital notification for posted credit memos
    Subtype = Test;

    var
        _GoodsItem: Record Item;
        _MembershipItem: Record Item;
        _TicketItem: Record Item;
        _VoucherType: Record "NPR NpRv Voucher Type";
        _Assert: Codeunit Assert;
        _LibrarySales: Codeunit "Library - Sales";
        _LibraryUtility: Codeunit "Library - Utility";
        _Initialized: Boolean;
        _LastMessage: Text;
        _AdmissionCodeTok: Label 'DIGNOTIF', Locked = true;
        _MembershipCodeTok: Label 'DIGNOTIF', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvoiceForTicketsSendsTheTickets()
    var
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
    begin
        // [SCENARIO] Posting the invoice of a webshop order with tickets queues a notification with those tickets.
        Initialize();

        // [GIVEN] A webshop order for an item whose ticket has been issued
        CreateTicketOrder(SalesHeader, Ticket);

        // [WHEN] The order is posted
        PostOrder(SalesHeader, SalesInvoiceHeader);

        // [THEN] The invoice has a notification with the ticket and nothing else
        AssertOnlyAssetSent(SalesInvoiceHeader.SystemId, Database::"NPR TM Ticket", Ticket.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoForTicketsSendsNothing()
    var
        CreditMemoHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
    begin
        // [SCENARIO] Posting a credit memo for a webshop order with tickets does not send the refunded tickets to the customer again.
        Initialize();

        // [GIVEN] An invoiced webshop order for an item whose ticket has been issued
        PostTicketOrder(SalesInvoiceHeader, Ticket);
        // [GIVEN] A credit memo for the invoice
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);

        // [WHEN] The credit memo is posted
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);

        // [THEN] The credit memo has no notification
        AssertNothingSent(SalesCrMemoHeader.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoForMembershipSendsNothing()
    var
        CreditMemoHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        // [SCENARIO] Posting a credit memo for a webshop order with a membership does not send the membership to the customer again.
        Initialize();

        // [GIVEN] An invoiced webshop order for an item that sold a membership
        CreateWebshopOrder(SalesHeader);
        AddItemLine(SalesHeader, _MembershipItem);
        CreateMembership(SalesHeader."NPR External Order No.");
        PostOrder(SalesHeader, SalesInvoiceHeader);
        // [GIVEN] A credit memo for the invoice
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);

        // [WHEN] The credit memo is posted
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);

        // [THEN] The credit memo has no notification
        AssertNothingSent(SalesCrMemoHeader.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoRefundedToNewVoucherSendsOnlyThatVoucher()
    var
        CreditMemoHeader: Record "Sales Header";
        NewVoucher: Record "NPR NpRv Voucher";
        SpentVoucher: Record "NPR NpRv Voucher";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
    begin
        // [SCENARIO] When a ticket order paid with a voucher is refunded, the credit memo sends the new voucher the refund created and not the refunded tickets.
        Initialize();

        // [GIVEN] An invoiced webshop order with a ticket, paid in full with a voucher
        CreateTicketOrder(SalesHeader, Ticket);
        PayWithVoucher(SalesHeader, SpentVoucher);
        PostOrder(SalesHeader, SalesInvoiceHeader);
        // [GIVEN] A credit memo for the invoice that pays the voucher payment back
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);
        AddVoucherRefund(CreditMemoHeader, SpentVoucher);

        // [WHEN] The credit memo is posted
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);

        // [THEN] The credit memo has a notification with the new voucher and nothing else
        FindVoucherIssuedByCreditMemo(SalesCrMemoHeader."No.", NewVoucher);
        AssertOnlyAssetSent(SalesCrMemoHeader.SystemId, Database::"NPR NpRv Voucher", NewVoucher.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvoiceForSoldVoucherSendsTheVoucher()
    var
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Voucher: Record "NPR NpRv Voucher";
        VoucherNo: Code[20];
    begin
        // [SCENARIO] Posting the invoice of a webshop order that sells a voucher queues a notification with that voucher.
        Initialize();

        // [GIVEN] A webshop order that sells a voucher
        CreateWebshopOrder(SalesHeader);
        VoucherNo := AddSoldVoucherLine(SalesHeader);

        // [WHEN] The order is posted
        PostOrder(SalesHeader, SalesInvoiceHeader);

        // [THEN] The invoice has a notification with the voucher and nothing else
        Voucher.Get(VoucherNo);
        AssertOnlyAssetSent(SalesInvoiceHeader.SystemId, Database::"NPR NpRv Voucher", Voucher.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoForSoldVoucherSendsNothing()
    var
        CreditMemoHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Voucher: Record "NPR NpRv Voucher";
    begin
        // [SCENARIO] Posting a credit memo for a webshop order that sold a voucher does not send the returned voucher to the customer again.
        Initialize();

        // [GIVEN] An invoiced webshop order that sold a voucher
        PostVoucherOrder(SalesInvoiceHeader, Voucher);
        // [GIVEN] A credit memo for the invoice that takes the voucher back
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);
        AddReturnedVoucher(CreditMemoHeader, Voucher);

        // [WHEN] The credit memo is posted
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);

        // [THEN] The credit memo has no notification
        AssertNothingSent(SalesCrMemoHeader.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmRecipientModalPageHandler,StoreMessageHandler')]
    procedure ManualSendOnCreditMemoForTicketsReportsNoAssets()
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
        DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
    begin
        // [SCENARIO] Sending the digital notification by hand from a credit memo that refunded tickets reports that there is nothing to send.
        Initialize();

        // [GIVEN] A posted credit memo for a webshop order with a ticket
        PostTicketOrder(SalesInvoiceHeader, Ticket);
        PostCreditMemoForInvoice(SalesInvoiceHeader, SalesCrMemoHeader);
        Commit();

        // [WHEN] The notification is sent by hand from the credit memo
        DigitalOrderNotifMgt.SendDigitalOrderNotificationManual(SalesCrMemoHeader, "NPR Dig. Notif. Type"::"Digital Assets");

        // [THEN] The user is told that the document has no digital assets
        _Assert.ExpectedMessage('No digital assets', _LastMessage);
        // [THEN] The credit memo has no notification
        AssertNothingSent(SalesCrMemoHeader.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoLineForTicketIsNotADigitalAssetInTheEmail()
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        TempHeaderBuffer: Record "NPR Digital Doc. Header Buffer" temporary;
        TempLineBuffer: Record "NPR Digital Doc. Line Buffer" temporary;
        Ticket: Record "NPR TM Ticket";
        DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
        AssetType: Enum "NPR Dig. Notif. Asset Type";
    begin
        // [SCENARIO] The e-mail of a credit memo does not present a refunded ticket line as a digital asset.
        Initialize();

        // [GIVEN] A posted credit memo for a webshop order with a ticket
        PostTicketOrder(SalesInvoiceHeader, Ticket);
        PostCreditMemoForInvoice(SalesInvoiceHeader, SalesCrMemoHeader);
        // [GIVEN] The document data the e-mail is built from
        DigitalOrderNotifMgt.PopulateBuffersFromCrMemo(SalesCrMemoHeader, "NPR Dig. Notif. Type"::"Digital Assets", TempHeaderBuffer, TempLineBuffer);
        TempLineBuffer.SetRange("No.", _TicketItem."No.");
        TempLineBuffer.FindFirst();

        // [WHEN] The asset type of the ticket line is determined
        AssetType := DigitalOrderNotifMgt.IdentifyAssetType(TempHeaderBuffer, TempLineBuffer);

        // [THEN] The line is not a digital asset
        _Assert.AreEqual(AssetType::None, AssetType, 'A refunded ticket line must not be presented as a digital asset.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvoiceEmailListsTheTickets()
    var
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
        Content: JsonObject;
        ExternalTicketNoToken: JsonToken;
        TicketToken: JsonToken;
    begin
        // [SCENARIO] The data of the e-mail sent for an invoice lists the tickets of the order, so a template can show them.
        Initialize();

        // [GIVEN] The notification of an invoiced webshop order with a ticket
        CreateTicketOrder(SalesHeader, Ticket);
        PostOrder(SalesHeader, SalesInvoiceHeader);

        // [WHEN] The data of the e-mail is built
        Content := GetEmailContent(SalesInvoiceHeader.SystemId);

        // [THEN] The ticket of the order is listed, and nothing else
        _Assert.AreEqual(1, TicketsInEmail(Content).Count(), 'The e-mail of an invoice must list the ticket.');
        TicketsInEmail(Content).Get(0, TicketToken);
        TicketToken.AsObject().Get('ticket_external_no', ExternalTicketNoToken);
        _Assert.AreEqual(Ticket."External Ticket No.", ExternalTicketNoToken.AsValue().AsText(), 'The e-mail must list the ticket of the order.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoEmailDoesNotListTheRefundedTickets()
    var
        CreditMemoHeader: Record "Sales Header";
        SpentVoucher: Record "NPR NpRv Voucher";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
        Content: JsonObject;
    begin
        // [SCENARIO] When a ticket order paid with a voucher is refunded, the data of the e-mail with the new voucher does not list the refunded tickets.
        Initialize();

        // [GIVEN] The notification of a credit memo that refunded a ticket order to a new voucher
        CreateTicketOrder(SalesHeader, Ticket);
        PayWithVoucher(SalesHeader, SpentVoucher);
        PostOrder(SalesHeader, SalesInvoiceHeader);
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);
        AddVoucherRefund(CreditMemoHeader, SpentVoucher);
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);

        // [WHEN] The data of the e-mail is built
        Content := GetEmailContent(SalesCrMemoHeader.SystemId);

        // [THEN] No ticket is listed
        _Assert.AreEqual(0, TicketsInEmail(Content).Count(), 'The e-mail of a credit memo must not list the refunded ticket.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoPostedUnderItsOwnNoSendsItsOwnRefundVoucher()
    var
        CreditMemoHeader: Record "Sales Header";
        NewerCreditMemoHeader: Record "Sales Header";
        NewVoucher: Record "NPR NpRv Voucher";
        SpentVoucher: Record "NPR NpRv Voucher";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
        SalesPost: Codeunit "Sales-Post";
        CreditMemoNo: Code[20];
    begin
        // [SCENARIO] A credit memo whose number series is also its posting series keeps its refund payment and sends its own refund voucher, although a newer credit memo has taken the next number of the series.
        Initialize();

        // [GIVEN] An invoiced webshop order with a ticket, paid in full with a voucher
        CreateTicketOrder(SalesHeader, Ticket);
        PayWithVoucher(SalesHeader, SpentVoucher);
        PostOrder(SalesHeader, SalesInvoiceHeader);
        // [GIVEN] A credit memo that pays the voucher payment back and is posted under its own number
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);
        AddVoucherRefund(CreditMemoHeader, SpentVoucher);
        PostUnderOwnNo(CreditMemoHeader);
        CreditMemoNo := CreditMemoHeader."No.";
        // [GIVEN] A newer credit memo from the same number series
        _LibrarySales.CreateSalesHeader(NewerCreditMemoHeader, NewerCreditMemoHeader."Document Type"::"Credit Memo", SalesInvoiceHeader."Sell-to Customer No.");
        _Assert.AreEqual(CreditMemoHeader."No. Series", NewerCreditMemoHeader."No. Series", 'Both credit memos must take their number from the same series.');

        // [WHEN] The first credit memo is posted
        SalesPost.Run(CreditMemoHeader);

        // [THEN] It is posted under its own number
        _Assert.IsTrue(SalesCrMemoHeader.Get(CreditMemoNo), 'The credit memo must be posted under its own number.');
        // [THEN] The posted credit memo keeps the refund payment
        AssertPaymentLineOnPostedDocument(Database::"Sales Cr.Memo Header", SalesCrMemoHeader."No.");
        // [THEN] Its notification holds the voucher its refund created
        FindVoucherIssuedByCreditMemo(SalesCrMemoHeader."No.", NewVoucher);
        AssertOnlyAssetSent(SalesCrMemoHeader.SystemId, Database::"NPR NpRv Voucher", NewVoucher.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditMemoDoesNotSendARefundVoucherOfAnotherOrder()
    var
        CreditMemoHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Ticket: Record "NPR TM Ticket";
        SalesPost: Codeunit "Sales-Post";
        CreditMemoNo: Code[20];
    begin
        // [SCENARIO] A refund voucher of another order whose issue entry carries the credit memo's number, as the earlier posting number guess wrote it, is not sent with the credit memo.
        Initialize();

        // [GIVEN] An invoiced webshop order with a ticket
        PostTicketOrder(SalesInvoiceHeader, Ticket);
        // [GIVEN] A credit memo for the invoice that is posted under its own number
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);
        PostUnderOwnNo(CreditMemoHeader);
        CreditMemoNo := CreditMemoHeader."No.";
        // [GIVEN] A refund voucher of another order, issued under that number
        CreateRefundVoucherOfAnotherOrder(CreditMemoNo, _LibraryUtility.GenerateGUID());

        // [WHEN] The credit memo is posted
        SalesPost.Run(CreditMemoHeader);

        // [THEN] The credit memo has no notification
        SalesCrMemoHeader.Get(CreditMemoNo);
        AssertNothingSent(SalesCrMemoHeader.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmRecipientModalPageHandler,StoreMessageHandler')]
    procedure ManualSendOnCreditMemoWithoutOrderNoSendsNoVoucher()
    var
        CreditMemoHeader: Record "Sales Header";
        Customer: Record Customer;
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
    begin
        // [SCENARIO] Sending the digital notification by hand from a credit memo without a webshop order number never sends a voucher, not even one issued under its number for another document without an order number.
        Initialize();

        // [GIVEN] A posted credit memo without a webshop order number
        _LibrarySales.CreateCustomer(Customer);
        _LibrarySales.CreateSalesHeader(CreditMemoHeader, CreditMemoHeader."Document Type"::"Credit Memo", Customer."No.");
        CreditMemoHeader."Sell-to E-Mail" := 'jane@example.com';
        CreditMemoHeader.Modify(true);
        AddItemLine(CreditMemoHeader, _GoodsItem);
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);
        // [GIVEN] A refund voucher without an order number, issued under the credit memo's number
        CreateRefundVoucherOfAnotherOrder(SalesCrMemoHeader."No.", '');
        Commit();

        // [WHEN] The notification is sent by hand from the credit memo
        DigitalOrderNotifMgt.SendDigitalOrderNotificationManual(SalesCrMemoHeader, "NPR Dig. Notif. Type"::"Digital Assets");

        // [THEN] The user is told that the document has no digital assets
        _Assert.ExpectedMessage('No digital assets', _LastMessage);
        // [THEN] The credit memo has no notification
        AssertNothingSent(SalesCrMemoHeader.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvoicePaidWithALargerVoucherSendsTheChangeVoucher()
    var
        ChangeVoucher: Record "NPR NpRv Voucher";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        // [SCENARIO] When a webshop order is paid with a voucher worth more than the order, the invoice sends the voucher for the change.
        Initialize();

        // [GIVEN] A webshop order of 100 paid with the whole of a voucher of 150
        CreateWebshopOrder(SalesHeader);
        AddItemLine(SalesHeader, _GoodsItem);
        PayWithWholeVoucher(SalesHeader, 150);

        // [WHEN] The order is posted
        PostOrder(SalesHeader, SalesInvoiceHeader);

        // [THEN] The invoice has a notification with the voucher for the change and nothing else
        FindVoucherIssuedByInvoicePayment(SalesInvoiceHeader."No.", ChangeVoucher);
        AssertOnlyAssetSent(SalesInvoiceHeader.SystemId, Database::"NPR NpRv Voucher", ChangeVoucher.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvoicePostedUnderItsOwnNoKeepsItsPayment()
    var
        NewerInvoiceHeader: Record "Sales Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesPost: Codeunit "Sales-Post";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] An invoice whose number series is also its posting series keeps its payment, although a newer invoice has taken the next number of the series.
        Initialize();

        // [GIVEN] A webshop invoice paid by card and posted under its own number
        CreateWebshopDocument(SalesHeader, SalesHeader."Document Type"::Invoice);
        AddItemLine(SalesHeader, _TicketItem);
        AddCardPayment(SalesHeader);
        PostUnderOwnNo(SalesHeader);
        InvoiceNo := SalesHeader."No.";
        // [GIVEN] A newer invoice from the same number series
        _LibrarySales.CreateSalesHeader(NewerInvoiceHeader, NewerInvoiceHeader."Document Type"::Invoice, SalesHeader."Sell-to Customer No.");
        _Assert.AreEqual(SalesHeader."No. Series", NewerInvoiceHeader."No. Series", 'Both invoices must take their number from the same series.');

        // [WHEN] The first invoice is posted
        SalesPost.Run(SalesHeader);

        // [THEN] It is posted under its own number
        _Assert.IsTrue(SalesInvoiceHeader.Get(InvoiceNo), 'The invoice must be posted under its own number.');
        // [THEN] The posted invoice keeps the card payment
        AssertPaymentLineOnPostedDocument(Database::"Sales Invoice Header", SalesInvoiceHeader."No.");
    end;

    [ModalPageHandler]
    procedure ConfirmRecipientModalPageHandler(var InputDialog: TestPage "NPR Input Dialog")
    begin
        InputDialog.OK().Invoke();
    end;

    [MessageHandler]
    procedure StoreMessageHandler(Message: Text[1024])
    begin
        _LastMessage := Message;
    end;

    local procedure Initialize()
    var
        DigitalNotifSetup: Record "NPR Digital Notification Setup";
        GLSetup: Record "General Ledger Setup";
        NPDesignerSetup: Record "NPR NPDesignerSetup";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        SalesSetup: Record "Sales & Receivables Setup";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        _LastMessage := '';
        if _Initialized then
            exit;

        // Credit memos are not corrections here: a correction never sends a notification.
        GLSetup.Get();
        GLSetup."Mark Cr. Memos as Corrections" := false;
        GLSetup.Modify();
        _LibrarySales.SetPostedNoSeriesInSetup();
        SalesSetup.Get();
        SalesSetup."Credit Memo Nos." := _LibraryUtility.GetGlobalNoSeriesCode();
        SalesSetup."Invoice Nos." := _LibraryUtility.GetGlobalNoSeriesCode();
        SalesSetup.Modify();

        if not DigitalNotifSetup.Get() then
            DigitalNotifSetup.Insert();
        DigitalNotifSetup.Enabled := true;
        DigitalNotifSetup."Email Template Id Order" := 'DIGNOTIF';
        DigitalNotifSetup."Exclude Tickets From Manifest" := false;
        DigitalNotifSetup."Exclude Vouchers From Manifest" := false;
        DigitalNotifSetup.Modify();

        if not NPDesignerSetup.Get() then
            NPDesignerSetup.Insert();
        NPDesignerSetup.EnableManifest := true;
        NPDesignerSetup.Modify();

        NPRLibraryPOSMasterData.CreatePOSSetup(POSSetup);
        NPRLibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        NPRLibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        NPRLibraryPOSMasterData.CreatePOSUnit(POSUnit, POSStore.Code, POSPostingProfile.Code);
        NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(_TicketItem, POSUnit, POSStore);
        NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(_MembershipItem, POSUnit, POSStore);
        NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(_GoodsItem, POSUnit, POSStore);

        CreateVoucherType();
        CreateTicketSetup();
        CreateMembershipSetup();

        _Initialized := true;
        Commit();
    end;

    local procedure CreateVoucherType()
    var
        ReturnVoucherType: Record "NPR NpRv Ret. Vouch. Type";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        NPRLibraryPOSMasterData.CreateDefaultVoucherType(_VoucherType, false);
        _VoucherType.Code := 'DIGNOTIF';
        _VoucherType.PDFDesignerTemplateId := 'voucher-design';
        if not _VoucherType.Insert() then
            _VoucherType.Modify();
        // A refund of this voucher type is issued as a new voucher of the same type.
        if not ReturnVoucherType.Get(_VoucherType.Code) then
            NPRLibraryPOSMasterData.CreateReturnVoucherType(_VoucherType.Code, _VoucherType.Code);
    end;

    local procedure CreateTicketSetup()
    var
        TicketAdmissionBOM: Record "NPR TM Ticket Admission BOM";
    begin
        _TicketItem."NPR Ticket Type" := 'DIGNOTIF';
        _TicketItem.Modify();

        TicketAdmissionBOM."Item No." := _TicketItem."No.";
        TicketAdmissionBOM."Admission Code" := _AdmissionCodeTok;
        TicketAdmissionBOM.NPDesignerTemplateId := 'ticket-design';
        TicketAdmissionBOM.Insert();
    end;

    local procedure CreateMembershipSetup()
    var
        MemberNotificSetup: Record "NPR MM Member Notific. Setup";
        MembershipSalesSetup: Record "NPR MM Members. Sales Setup";
    begin
        MembershipSalesSetup.Type := MembershipSalesSetup.Type::ITEM;
        MembershipSalesSetup."No." := _MembershipItem."No.";
        MembershipSalesSetup."Membership Code" := _MembershipCodeTok;
        MembershipSalesSetup.Insert();

        MemberNotificSetup.Code := 'DIGNOTIF';
        MemberNotificSetup.Type := MemberNotificSetup.Type::WELCOME;
        MemberNotificSetup."Community Code" := _MembershipCodeTok;
        MemberNotificSetup."Membership Code" := _MembershipCodeTok;
        MemberNotificSetup.ManifestAsset := MemberNotificSetup.ManifestAsset::MEMBERSHIP;
        MemberNotificSetup.NPDesignerTemplateId := 'membership-design';
        if not MemberNotificSetup.Insert() then
            MemberNotificSetup.Modify();
    end;

    local procedure PostTicketOrder(var SalesInvoiceHeader: Record "Sales Invoice Header"; var Ticket: Record "NPR TM Ticket")
    var
        SalesHeader: Record "Sales Header";
    begin
        CreateTicketOrder(SalesHeader, Ticket);
        PostOrder(SalesHeader, SalesInvoiceHeader);
    end;

    local procedure CreateTicketOrder(var SalesHeader: Record "Sales Header"; var Ticket: Record "NPR TM Ticket")
    begin
        CreateWebshopOrder(SalesHeader);
        AddItemLine(SalesHeader, _TicketItem);
        CreateTicket(SalesHeader."NPR External Order No.", Ticket);
    end;

    local procedure PostVoucherOrder(var SalesInvoiceHeader: Record "Sales Invoice Header"; var Voucher: Record "NPR NpRv Voucher")
    var
        SalesHeader: Record "Sales Header";
        VoucherNo: Code[20];
    begin
        CreateWebshopOrder(SalesHeader);
        VoucherNo := AddSoldVoucherLine(SalesHeader);
        PostOrder(SalesHeader, SalesInvoiceHeader);
        Voucher.Get(VoucherNo);
    end;

    local procedure CreateWebshopOrder(var SalesHeader: Record "Sales Header")
    begin
        CreateWebshopDocument(SalesHeader, SalesHeader."Document Type"::Order);
    end;

    local procedure CreateWebshopDocument(var SalesHeader: Record "Sales Header"; DocumentType: Enum "Sales Document Type")
    var
        Customer: Record Customer;
    begin
        _LibrarySales.CreateCustomer(Customer);
        _LibrarySales.CreateSalesHeader(SalesHeader, DocumentType, Customer."No.");
        SalesHeader.Validate("Prices Including VAT", true);
        SalesHeader."Sell-to E-Mail" := 'jane@example.com';
        SalesHeader."NPR External Order No." := _LibraryUtility.GenerateGUID();
        SalesHeader.Modify(true);
    end;

    local procedure AddItemLine(SalesHeader: Record "Sales Header"; Item: Record Item)
    var
        SalesLine: Record "Sales Line";
    begin
        EnsureSalesPostingSetup(SalesHeader, Item."Gen. Prod. Posting Group", Item."VAT Prod. Posting Group");
        _LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, Item."No.", 1);
        SalesLine.Validate("Unit Price", 100);
        SalesLine.Modify(true);
    end;

    /// <summary>
    /// Adds a line that sells a new voucher, as the webshop import creates it, and returns the number the voucher gets when it is issued.
    /// </summary>
    local procedure AddSoldVoucherLine(SalesHeader: Record "Sales Header"): Code[20]
    var
        GLAccount: Record "G/L Account";
        SalesLine: Record "Sales Line";
        TempVoucher: Record "NPR NpRv Voucher" temporary;
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        GLAccount.Get(_VoucherType."Account No.");
        EnsureSalesPostingSetup(SalesHeader, GLAccount."Gen. Prod. Posting Group", GLAccount."VAT Prod. Posting Group");
        _LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::"G/L Account", GLAccount."No.", 1);
        SalesLine.Validate("Unit Price", 100);
        SalesLine.Modify(true);

        NpRvVoucherMgt.GenerateTempVoucher(_VoucherType, TempVoucher);
        InsertVoucherSalesLine(SalesHeader, SalesLine, TempVoucher);
        exit(TempVoucher."No.");
    end;

    /// <summary>
    /// Links a document line to the voucher it sells, or takes back on a credit memo.
    /// </summary>
    local procedure InsertVoucherSalesLine(SalesHeader: Record "Sales Header"; SalesLine: Record "Sales Line"; var Voucher: Record "NPR NpRv Voucher")
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
    begin
        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
        NpRvSalesLine."External Document No." := SalesHeader."NPR External Order No.";
        NpRvSalesLine."Document Type" := SalesLine."Document Type";
        NpRvSalesLine."Document No." := SalesLine."Document No.";
        NpRvSalesLine."Document Line No." := SalesLine."Line No.";
        NpRvSalesLine.Type := NpRvSalesLine.Type::"New Voucher";
        NpRvSalesLine."Voucher Type" := Voucher."Voucher Type";
        NpRvSalesLine."Voucher No." := Voucher."No.";
        NpRvSalesLine."Reference No." := Voucher."Reference No.";
        NpRvSalesLine.Description := Voucher.Description;
        NpRvSalesLine.Insert(true);
        NpRvSalesDocMgt.InsertNpRVSalesLineReference(NpRvSalesLine, Voucher);
    end;

    local procedure PayWithVoucher(SalesHeader: Record "Sales Header"; var Voucher: Record "NPR NpRv Voucher")
    var
        IssueEntry: Record "NPR NpRv Voucher Entry";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
    begin
        CreateVoucher(100, Voucher, IssueEntry);
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, Voucher."Reference No.");
    end;

    /// <summary>
    /// Pays with the whole voucher, as the webshop import does, also when the voucher is worth more than the order. The default payment module then adds a voucher for the change.
    /// </summary>
    local procedure PayWithWholeVoucher(SalesHeader: Record "Sales Header"; VoucherAmount: Decimal)
    var
        IssueEntry: Record "NPR NpRv Voucher Entry";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Voucher: Record "NPR NpRv Voucher";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
    begin
        CreateVoucher(VoucherAmount, Voucher, IssueEntry);
        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine.Type := NpRvSalesLine.Type::Payment;
        NpRvSalesLine."Voucher Type" := Voucher."Voucher Type";
        NpRvSalesLine."Voucher No." := Voucher."No.";
        NpRvSalesLine."Reference No." := Voucher."Reference No.";
        NpRvSalesLine.Description := Voucher.Description;
        NpRvSalesLine.Insert(true);
        NpRvSalesDocMgt.RedeemVoucher(SalesHeader, NpRvSalesLine, VoucherAmount);
    end;

    local procedure CreateVoucher(Amount: Decimal; var Voucher: Record "NPR NpRv Voucher"; var IssueEntry: Record "NPR NpRv Voucher Entry")
    begin
        Voucher.Init();
        Voucher."No." := _LibraryUtility.GenerateGUID();
        Voucher."Voucher Type" := _VoucherType.Code;
        Voucher."Reference No." := 'DN' + Voucher."No.";
        Voucher.Description := Voucher."Reference No.";
        Voucher."Account No." := _VoucherType."Account No.";
        Voucher.Insert();

        IssueEntry.Init();
        IssueEntry."Voucher No." := Voucher."No.";
        IssueEntry."Voucher Type" := Voucher."Voucher Type";
        IssueEntry."Entry Type" := IssueEntry."Entry Type"::"Issue Voucher";
        IssueEntry.Amount := Amount;
        IssueEntry."Remaining Amount" := IssueEntry.Amount;
        IssueEntry.Positive := true;
        IssueEntry.Open := true;
        IssueEntry."Posting Date" := WorkDate();
        IssueEntry.Insert();
    end;

    /// <summary>
    /// Issues a ticket for the webshop order, as the webshop does before the order reaches Business Central.
    /// </summary>
    local procedure CreateTicket(ExternalOrderNo: Code[20]; var Ticket: Record "NPR TM Ticket")
    var
        TicketAccessEntry: Record "NPR TM Ticket Access Entry";
        TicketReservationReq: Record "NPR TM Ticket Reservation Req.";
    begin
        TicketReservationReq.Init();
        TicketReservationReq."Session Token ID" := ExternalOrderNo;
        TicketReservationReq."External Order No." := ExternalOrderNo;
        TicketReservationReq."Request Status" := TicketReservationReq."Request Status"::CONFIRMED;
        TicketReservationReq."Item No." := _TicketItem."No.";
        TicketReservationReq."Admission Code" := _AdmissionCodeTok;
        TicketReservationReq.Insert();

        Ticket.Init();
        Ticket."No." := _LibraryUtility.GenerateGUID();
        Ticket."External Ticket No." := Ticket."No.";
        Ticket."Item No." := _TicketItem."No.";
        Ticket."Ticket Reservation Entry No." := TicketReservationReq."Entry No.";
        Ticket.Insert();

        TicketAccessEntry.Init();
        TicketAccessEntry."Ticket No." := Ticket."No.";
        TicketAccessEntry."Admission Code" := _AdmissionCodeTok;
        TicketAccessEntry.Quantity := 1;
        TicketAccessEntry.Insert();
    end;

    local procedure CreateMembership(ExternalOrderNo: Code[20])
    var
        Membership: Record "NPR MM Membership";
        MembershipEntry: Record "NPR MM Membership Entry";
    begin
        Membership.Init();
        Membership."External Membership No." := _LibraryUtility.GenerateGUID();
        Membership."Community Code" := _MembershipCodeTok;
        Membership."Membership Code" := _MembershipCodeTok;
        Membership.Insert();

        MembershipEntry.Init();
        MembershipEntry."Membership Entry No." := Membership."Entry No.";
        MembershipEntry."Document No." := ExternalOrderNo;
        MembershipEntry."Item No." := _MembershipItem."No.";
        MembershipEntry.Insert();
    end;

    local procedure PostOrder(var SalesHeader: Record "Sales Header"; var SalesInvoiceHeader: Record "Sales Invoice Header")
    begin
        SalesInvoiceHeader.Get(_LibrarySales.PostSalesDocument(SalesHeader, true, true));
    end;

    local procedure PostCreditMemoForInvoice(SalesInvoiceHeader: Record "Sales Invoice Header"; var SalesCrMemoHeader: Record "Sales Cr.Memo Header")
    var
        CreditMemoHeader: Record "Sales Header";
    begin
        CreateCreditMemo(SalesInvoiceHeader, CreditMemoHeader);
        PostCreditMemo(CreditMemoHeader, SalesCrMemoHeader);
    end;

    /// <summary>
    /// Creates a credit memo for everything on the invoice, with the order number of the webshop order, as a refund made in the webshop arrives.
    /// </summary>
    local procedure CreateCreditMemo(SalesInvoiceHeader: Record "Sales Invoice Header"; var CreditMemoHeader: Record "Sales Header")
    var
        SalesInvoiceLine: Record "Sales Invoice Line";
        SalesLine: Record "Sales Line";
    begin
        _LibrarySales.CreateSalesHeader(CreditMemoHeader, CreditMemoHeader."Document Type"::"Credit Memo", SalesInvoiceHeader."Sell-to Customer No.");
        CreditMemoHeader.Validate("Prices Including VAT", true);
        CreditMemoHeader."Sell-to E-Mail" := SalesInvoiceHeader."Sell-to E-Mail";
        CreditMemoHeader."NPR External Order No." := SalesInvoiceHeader."NPR External Order No.";
        CreditMemoHeader.Modify(true);

        SalesInvoiceLine.SetRange("Document No.", SalesInvoiceHeader."No.");
        SalesInvoiceLine.FindSet();
        repeat
            _LibrarySales.CreateSalesLine(SalesLine, CreditMemoHeader, SalesInvoiceLine.Type, SalesInvoiceLine."No.", SalesInvoiceLine.Quantity);
            SalesLine.Validate("Unit Price", SalesInvoiceLine."Unit Price");
            SalesLine.Modify(true);
        until SalesInvoiceLine.Next() = 0;
    end;

    local procedure AddReturnedVoucher(CreditMemoHeader: Record "Sales Header"; var Voucher: Record "NPR NpRv Voucher")
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.SetRange("Document Type", CreditMemoHeader."Document Type");
        SalesLine.SetRange("Document No.", CreditMemoHeader."No.");
        SalesLine.FindFirst();
        InsertVoucherSalesLine(CreditMemoHeader, SalesLine, Voucher);
    end;

    local procedure AddVoucherRefund(CreditMemoHeader: Record "Sales Header"; Voucher: Record "NPR NpRv Voucher")
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"Sales Header";
        PaymentLine."Document Type" := CreditMemoHeader."Document Type";
        PaymentLine."Document No." := CreditMemoHeader."No.";
        PaymentLine."Line No." := 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::Voucher;
        PaymentLine."No." := Voucher."Reference No.";
        PaymentLine."Account Type" := PaymentLine."Account Type"::"G/L Account";
        PaymentLine."Account No." := Voucher."Account No.";
        PaymentLine."Source Table No." := Database::"NPR NpRv Voucher";
        PaymentLine."Source No." := Voucher."No.";
        PaymentLine."Posting Date" := CreditMemoHeader."Posting Date";
        PaymentLine.Amount := 100;
        PaymentLine.Insert(true);
    end;

    /// <summary>
    /// Creates a refund voucher of another order whose issue entry carries the credit memo's number, as the earlier posting number guess wrote it.
    /// </summary>
    local procedure CreateRefundVoucherOfAnotherOrder(CreditMemoNo: Code[20]; OtherOrderNo: Code[20])
    var
        IssueEntry: Record "NPR NpRv Voucher Entry";
        Voucher: Record "NPR NpRv Voucher";
    begin
        CreateVoucher(100, Voucher, IssueEntry);
        IssueEntry."Document Type" := IssueEntry."Document Type"::"Credit Memo";
        IssueEntry."Document No." := CreditMemoNo;
        IssueEntry."External Document No." := OtherOrderNo;
        IssueEntry.Modify();
    end;

    local procedure AddCardPayment(SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibraryERM: Codeunit "Library - ERM";
    begin
        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"Sales Header";
        PaymentLine."Document Type" := SalesHeader."Document Type";
        PaymentLine."Document No." := SalesHeader."No.";
        PaymentLine."Line No." := 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine."Account Type" := PaymentLine."Account Type"::"G/L Account";
        PaymentLine."Account No." := LibraryERM.CreateGLAccountNo();
        PaymentLine."Posting Date" := SalesHeader."Posting Date";
        PaymentLine.Amount := 100;
        PaymentLine.Insert(true);
    end;

    local procedure PostCreditMemo(var CreditMemoHeader: Record "Sales Header"; var SalesCrMemoHeader: Record "Sales Cr.Memo Header")
    begin
        SalesCrMemoHeader.Get(_LibrarySales.PostSalesDocument(CreditMemoHeader, true, true));
    end;

    /// <summary>
    /// Makes the document's number series its posting series too. Business Central then leaves "Posting No." blank and posts the document under its own number. Post such a document with Sales-Post itself: Library - Sales fills "Posting No." first.
    /// </summary>
    local procedure PostUnderOwnNo(var SalesHeader: Record "Sales Header")
    begin
        SalesHeader.TestField("No. Series");
        SalesHeader."Posting No. Series" := SalesHeader."No. Series";
        SalesHeader.Modify();
    end;

    local procedure EnsureSalesPostingSetup(SalesHeader: Record "Sales Header"; GenProdPostingGroup: Code[20]; VATProdPostingGroup: Code[20])
    var
        GeneralPostingSetup: Record "General Posting Setup";
        LibraryERM: Codeunit "Library - ERM";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        GeneralPostingSetup."Gen. Bus. Posting Group" := SalesHeader."Gen. Bus. Posting Group";
        GeneralPostingSetup."Gen. Prod. Posting Group" := GenProdPostingGroup;
        if not GeneralPostingSetup.Find() then begin
            GeneralPostingSetup.Init();
            GeneralPostingSetup.Insert();
        end;
        LibraryERM.SetGeneralPostingSetupSalesAccounts(GeneralPostingSetup);
        GeneralPostingSetup.Modify();
        NPRLibraryPOSMasterData.CreateVATPostingSetupForSaleItem(CopyStr(SalesHeader."VAT Bus. Posting Group", 1, 10), CopyStr(VATProdPostingGroup, 1, 10));
    end;

    local procedure FindVoucherIssuedByInvoicePayment(InvoiceNo: Code[20]; var Voucher: Record "NPR NpRv Voucher")
    var
        VoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::"Issue Voucher");
        VoucherEntry.SetRange("Document Type", VoucherEntry."Document Type"::Invoice);
        VoucherEntry.SetRange("Document No.", InvoiceNo);
        VoucherEntry.SetRange("Document Line No.", 0);
        _Assert.AreEqual(1, VoucherEntry.Count(), 'The payment must create one voucher for the change in this scenario.');
        VoucherEntry.FindFirst();
        Voucher.Get(VoucherEntry."Voucher No.");
    end;

    local procedure FindVoucherIssuedByCreditMemo(CreditMemoNo: Code[20]; var Voucher: Record "NPR NpRv Voucher")
    var
        VoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::"Issue Voucher");
        VoucherEntry.SetRange("Document Type", VoucherEntry."Document Type"::"Credit Memo");
        VoucherEntry.SetRange("Document No.", CreditMemoNo);
        _Assert.AreEqual(1, VoucherEntry.Count(), 'The refund must create one new voucher for this scenario.');
        VoucherEntry.FindFirst();
        Voucher.Get(VoucherEntry."Voucher No.");
    end;

    local procedure GetEmailContent(SourceDocumentId: Guid): JsonObject
    var
        DigitalNotifEntry: Record "NPR Digital Notification Entry";
        DigNotifDataProvider: Codeunit "NPR NPEmailDigNotifDataProv";
        RecRef: RecordRef;
    begin
        DigitalNotifEntry.SetRange("Source Document Id", SourceDocumentId);
        DigitalNotifEntry.FindFirst();
        RecRef.GetTable(DigitalNotifEntry);
        exit(DigNotifDataProvider.GetContent(RecRef));
    end;

    local procedure TicketsInEmail(Content: JsonObject): JsonArray
    var
        TicketsToken: JsonToken;
    begin
        Content.Get('tickets', TicketsToken);
        exit(TicketsToken.AsArray());
    end;

    local procedure AssertPaymentLineOnPostedDocument(PostedDocumentTableNo: Integer; PostedDocumentNo: Code[20])
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", PostedDocumentTableNo);
        PaymentLine.SetRange("Document No.", PostedDocumentNo);
        _Assert.RecordIsNotEmpty(PaymentLine);
    end;

    local procedure AssertNothingSent(SourceDocumentId: Guid)
    var
        DigitalNotifEntry: Record "NPR Digital Notification Entry";
    begin
        DigitalNotifEntry.SetRange("Source Document Id", SourceDocumentId);
        _Assert.RecordIsEmpty(DigitalNotifEntry);
    end;

    local procedure AssertOnlyAssetSent(SourceDocumentId: Guid; AssetTableNo: Integer; AssetId: Guid)
    var
        DigitalNotifEntry: Record "NPR Digital Notification Entry";
        Manifest: Record "NPR NPDesignerManifest";
        ManifestLine: Record "NPR NPDesignerManifestLine";
    begin
        DigitalNotifEntry.SetRange("Source Document Id", SourceDocumentId);
        _Assert.AreEqual(1, DigitalNotifEntry.Count(), 'The document must have one notification.');
        DigitalNotifEntry.FindFirst();
        _Assert.AreEqual('jane@example.com', DigitalNotifEntry."Recipient E-mail", 'The notification must go to the customer of the order.');

        Manifest.SetRange(ManifestId, DigitalNotifEntry."Manifest ID");
        Manifest.FindFirst();
        ManifestLine.SetRange(EntryNo, Manifest.EntryNo);
        _Assert.AreEqual(1, ManifestLine.Count(), 'The notification must hold one asset.');
        ManifestLine.FindFirst();
        _Assert.AreEqual(AssetTableNo, ManifestLine.AssetTableNumber, 'The notification holds the wrong type of asset.');
        _Assert.AreEqual(AssetId, ManifestLine.AssetId, 'The notification holds the wrong asset.');
    end;
}
