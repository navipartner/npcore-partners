#if not BC17
codeunit 85547 "NPR Spfy Pmt Line Alloc Tests"
{
    // [FEATURE] Shopify payment lines from order transactions
    // The capture task rebuilds an invoice's payment lines from the order's Shopify transactions. The card authorization
    // sorts before the gift card here, as it did on the production order, so a line sized in transaction id order alone
    // would take the whole invoice. Both queues are covered: the NC task codeunit and its Shopify Task List sibling.
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _LibrarySpfyLegacyReturn: Codeunit "NPR Library Spfy Legacy Return";
        _Assert: Codeunit Assert;
        _StoreCodeLbl: Label 'SPFYPMTALLOC', Locked = true;
        _AuthorizationTxnId: Text[30];
        _GiftCardTxnId: Text[30];
        _GiftCardRefundTxnId: Text[30];
        _CardSaleTxnId: Text[30];
        _CardRefundTxnId: Text[30];
        _CapturedAuthorizationTxnId: Text[30];
        _PointsTxnId: Text[30];
        _TestSeed: Integer;
        _CardRefundScenario: Option SkipFirst,SkipLast,GiftFirst,GiftLast,DeleteFirst,DeleteOnSecondInvoice,InsufficientCoverage,SkipGiftAndCard,DeleteGiftSkipCard,DeleteGiftAndCard;
        _SecondCardRefundScenario: Option KeepGift,DeleteGift,SkipGift,ZeroFirstCard;
        _GiftCardIdLbl: Label '2381009', Locked = true;
        _GiftCardId: Text[30];
        _GatewayLbl: Label 'altapay_mobilepay', Locked = true;

    [Test]
    procedure GiftCardLineOnInvoice_NcQueue_AddsNoCardLine()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an invoice the gift card already pays in full gets no card line, so nothing is left to capture.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying the gift card's voucher line of 59.95
        InvoiceNo := 'SPFYPA-NC1';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] No card line is added and the payment lines still add up to the invoice
        _Assert.AreEqual(0, InvoiceLineCount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The gift card already pays the invoice, so the card must get no line.');
        _Assert.AreEqual(59.95, InvoiceLinesTotal(InvoiceNo), 'The payment lines must never add up to more than the invoice.');
    end;

    [Test]
    procedure GiftCardLineOnInvoice_TaskList_AddsNoCardLine()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, an invoice the gift card already pays in full gets no card line, so nothing is left to capture.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying the gift card's voucher line of 59.95
        InvoiceNo := 'SPFYPA-TL1';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] No card line is added and the payment lines still add up to the invoice
        _Assert.AreEqual(0, InvoiceLineCount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The gift card already pays the invoice, so the card must get no line.');
        _Assert.AreEqual(59.95, InvoiceLinesTotal(InvoiceNo), 'The payment lines must never add up to more than the invoice.');
    end;

    [Test]
    procedure EmptyInvoice_NcQueue_GiftCardPaysBeforeCard()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card the invoice total fits in takes the whole invoice before the card, though the card's transaction sorts first.
        Initialize();

        // [GIVEN] Invoice 59.95 without payment lines
        InvoiceNo := 'SPFYPA-NC2';
        InsertInvoice(InvoiceNo, 59.95);

        // [WHEN] The payment lines are built from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The gift card pays the 59.95 and the card gets no line
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'Shopify already took the gift card money, so the gift card must pay the invoice first.');
        _Assert.AreEqual(0, InvoiceLineCount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'Nothing is left for the card once the gift card pays the invoice.');
    end;

    [Test]
    procedure EmptyInvoice_TaskList_GiftCardPaysBeforeCard()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card the invoice total fits in takes the whole invoice before the card, though the card's transaction sorts first.
        Initialize();

        // [GIVEN] Invoice 59.95 without payment lines
        InvoiceNo := 'SPFYPA-TL2';
        InsertInvoice(InvoiceNo, 59.95);

        // [WHEN] The payment lines are built from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The gift card pays the 59.95 and the card gets no line
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'Shopify already took the gift card money, so the gift card must pay the invoice first.');
        _Assert.AreEqual(0, InvoiceLineCount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'Nothing is left for the card once the gift card pays the invoice.');
    end;

    [Test]
    procedure GiftCardLinePaysPart_NcQueue_CardGetsTheRest()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the card line gets only what the gift card line already on the invoice leaves of its total.
        Initialize();

        // [GIVEN] Invoice 400 carrying the gift card's voucher line of 300
        InvoiceNo := 'SPFYPA-NC3';
        InsertInvoice(InvoiceNo, 400);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 300, _GiftCardTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line is 100 and keeps the authorized 209.92 as its requested amount
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must cover only what the gift card leaves.');
        _Assert.AreEqual(209.92, CardRequestedAmount(InvoiceNo), 'The requested amount stays the authorized amount.');
    end;

    [Test]
    procedure GiftCardLinePaysPart_TaskList_CardGetsTheRest()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, the card line gets only what the gift card line already on the invoice leaves of its total.
        Initialize();

        // [GIVEN] Invoice 400 carrying the gift card's voucher line of 300
        InvoiceNo := 'SPFYPA-TL3';
        InsertInvoice(InvoiceNo, 400);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 300, _GiftCardTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line is 100 and keeps the authorized 209.92 as its requested amount
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must cover only what the gift card leaves.');
        _Assert.AreEqual(209.92, CardRequestedAmount(InvoiceNo), 'The requested amount stays the authorized amount.');
    end;

    [Test]
    procedure InvoiceCoversBoth_NcQueue_BothPaymentsInFull()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an invoice as large as both payments gets the gift card and the card in full.
        Initialize();

        // [GIVEN] Invoice 509.92 without payment lines
        InvoiceNo := 'SPFYPA-NC4';
        InsertInvoice(InvoiceNo, 509.92);

        // [WHEN] The payment lines are built from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The gift card line is 300 and the card line 209.92
        _Assert.AreEqual(300, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card line must carry the whole gift card payment.');
        _Assert.AreEqual(209.92, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must carry the whole authorization.');
    end;

    [Test]
    procedure InvoiceCoversBoth_TaskList_BothPaymentsInFull()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, an invoice as large as both payments gets the gift card and the card in full.
        Initialize();

        // [GIVEN] Invoice 509.92 without payment lines
        InvoiceNo := 'SPFYPA-TL4';
        InsertInvoice(InvoiceNo, 509.92);

        // [WHEN] The payment lines are built from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The gift card line is 300 and the card line 209.92
        _Assert.AreEqual(300, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card line must carry the whole gift card payment.');
        _Assert.AreEqual(209.92, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must carry the whole authorization.');
    end;

    [Test]
    procedure PartlyRefundedGiftCard_NcQueue_LineTakesNetAmount()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card partly refunded in Shopify pays only what is left of it after the refund.
        Initialize();

        // [GIVEN] Invoice 509.92 without payment lines
        InvoiceNo := 'SPFYPA-NC5';
        InsertInvoice(InvoiceNo, 509.92);

        // [WHEN] The payment lines are built from a card authorization of 209.92, a gift card sale of 300 and a refund of 100 to the gift card
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), RefundedGiftCardJson(209.92, 300, 100));

        // [THEN] The gift card line is the 200 left after the refund and the card line keeps its whole authorization
        _Assert.AreEqual(200, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card line must not include money Shopify gave back to the card.');
        _Assert.AreEqual(209.92, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must carry the whole authorization.');
    end;

    [Test]
    procedure PartlyRefundedGiftCard_TaskList_LineTakesNetAmount()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card partly refunded in Shopify pays only what is left of it after the refund.
        Initialize();

        // [GIVEN] Invoice 509.92 without payment lines
        InvoiceNo := 'SPFYPA-TL5';
        InsertInvoice(InvoiceNo, 509.92);

        // [WHEN] The payment lines are built from a card authorization of 209.92, a gift card sale of 300 and a refund of 100 to the gift card
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), RefundedGiftCardJson(209.92, 300, 100));

        // [THEN] The gift card line is the 200 left after the refund and the card line keeps its whole authorization
        _Assert.AreEqual(200, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card line must not include money Shopify gave back to the card.');
        _Assert.AreEqual(209.92, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must carry the whole authorization.');
    end;

    [Test]
    procedure SecondInvoice_NcQueue_GiftCardGivesOnlyWhatTheFirstLeft()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the second invoice of an order gets only what the first invoice left of the gift card.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card already paid 59.95
        FirstInvoiceNo := 'SPFYPA-NC10A';
        InsertInvoice(FirstInvoiceNo, 59.95);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);

        // [GIVEN] A second invoice of 449.97 without payment lines
        SecondInvoiceNo := 'SPFYPA-NC10B';
        InsertInvoice(SecondInvoiceNo, 449.97);

        // [WHEN] The second invoice's payment lines are built from the gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(SecondInvoiceNo), GiftCardOnlyJson(300));

        // [THEN] The gift card gives only the 240.05 it has left, not its whole 300 again
        _Assert.AreEqual(240.05, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card must not be counted again on a second invoice.');
    end;

    [Test]
    procedure SecondInvoice_TaskList_GiftCardGivesOnlyWhatTheFirstLeft()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, the second invoice of an order gets only what the first invoice left of the gift card.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card already paid 59.95
        FirstInvoiceNo := 'SPFYPA-TL10A';
        InsertInvoice(FirstInvoiceNo, 59.95);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);

        // [GIVEN] A second invoice of 449.97 without payment lines
        SecondInvoiceNo := 'SPFYPA-TL10B';
        InsertInvoice(SecondInvoiceNo, 449.97);

        // [WHEN] The second invoice's payment lines are built from the gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(SecondInvoiceNo), GiftCardOnlyJson(300));

        // [THEN] The gift card gives only the 240.05 it has left, not its whole 300 again
        _Assert.AreEqual(240.05, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card must not be counted again on a second invoice.');
    end;

    [Test]
    procedure GiftCardRefundWithoutCreditDocument_NcQueue_StaysOffTheSecondInvoice()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card refund no credit document has booked yet stays subtracted from what the gift card pays on a later invoice, and the card pays the rest.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card paid 60
        FirstInvoiceNo := 'SPFYPA-NC24A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 60, _GiftCardTxnId);

        // [GIVEN] A second invoice of 120 without payment lines
        SecondInvoiceNo := 'SPFYPA-NC24B';
        InsertInvoice(SecondInvoiceNo, 120);

        // [WHEN] The second invoice's payment lines are built from a card authorization of 100 and a gift card sale of 100 of which 20 was refunded
        UpdatePaymentLines(false, InvoiceRecordId(SecondInvoiceNo), RefundedGiftCardJson(100, 100, 20));

        // [THEN] The gift card pays the 20 it has left and the card pays 100
        _Assert.AreEqual(20, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund no credit document booked must stay off the gift card.');
        _Assert.AreEqual(100, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay what the gift card cannot.');
    end;

    [Test]
    procedure GiftCardRefundOnCreditMemo_NcQueue_IsNotSubtractedTwice()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card refund a credit memo already booked for goods of the first invoice does not also shrink what the gift card pays on a later invoice.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card paid 60
        FirstInvoiceNo := 'SPFYPA-NC25A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 60, _GiftCardTxnId);

        // [GIVEN] A posted credit memo whose payment line books the gift card refund of 20
        AddCreditMemoPaymentLine('SPFYPA-NC25C', 20, _GiftCardRefundTxnId);

        // [GIVEN] A second invoice of 120 without payment lines
        SecondInvoiceNo := 'SPFYPA-NC25B';
        InsertInvoice(SecondInvoiceNo, 120);

        // [WHEN] The second invoice's payment lines are built from a card authorization of 100 and a gift card sale of 100 of which 20 was refunded
        UpdatePaymentLines(false, InvoiceRecordId(SecondInvoiceNo), RefundedGiftCardJson(100, 100, 20));

        // [THEN] The gift card pays the 40 it still has for this invoice and the card pays 80
        _Assert.AreEqual(40, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund the credit memo paid back must not be subtracted again.');
        _Assert.AreEqual(80, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay only what the gift card leaves.');
    end;

    [Test]
    procedure GiftCardRefundWithoutCreditDocument_TaskList_StaysOffTheSecondInvoice()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card refund no credit document has booked yet stays subtracted from what the gift card pays on a later invoice, and the card pays the rest.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card paid 60
        FirstInvoiceNo := 'SPFYPA-TL24A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 60, _GiftCardTxnId);

        // [GIVEN] A second invoice of 120 without payment lines
        SecondInvoiceNo := 'SPFYPA-TL24B';
        InsertInvoice(SecondInvoiceNo, 120);

        // [WHEN] The second invoice's payment lines are built from a card authorization of 100 and a gift card sale of 100 of which 20 was refunded
        UpdatePaymentLines(true, InvoiceRecordId(SecondInvoiceNo), RefundedGiftCardJson(100, 100, 20));

        // [THEN] The gift card pays the 20 it has left and the card pays 100
        _Assert.AreEqual(20, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund no credit document booked must stay off the gift card.');
        _Assert.AreEqual(100, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay what the gift card cannot.');
    end;

    [Test]
    procedure GiftCardRefundOnCreditMemo_TaskList_IsNotSubtractedTwice()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card refund a credit memo already booked for goods of the first invoice does not also shrink what the gift card pays on a later invoice.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card paid 60
        FirstInvoiceNo := 'SPFYPA-TL25A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 60, _GiftCardTxnId);

        // [GIVEN] A posted credit memo whose payment line books the gift card refund of 20
        AddCreditMemoPaymentLine('SPFYPA-TL25C', 20, _GiftCardRefundTxnId);

        // [GIVEN] A second invoice of 120 without payment lines
        SecondInvoiceNo := 'SPFYPA-TL25B';
        InsertInvoice(SecondInvoiceNo, 120);

        // [WHEN] The second invoice's payment lines are built from a card authorization of 100 and a gift card sale of 100 of which 20 was refunded
        UpdatePaymentLines(true, InvoiceRecordId(SecondInvoiceNo), RefundedGiftCardJson(100, 100, 20));

        // [THEN] The gift card pays the 40 it still has for this invoice and the card pays 80
        _Assert.AreEqual(40, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund the credit memo paid back must not be subtracted again.');
        _Assert.AreEqual(80, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay only what the gift card leaves.');
    end;

    [Test]
    procedure GiftCardRefundOfInvoicedGoodsBeforeItsCreditMemo_NcQueue_LeavesTheRefundOpen()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card refund for goods of the first invoice whose credit memo the refund import has not created yet stays subtracted, so a later invoice keeps the refund open until that credit memo settles it.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card paid 60
        FirstInvoiceNo := 'SPFYPA-NC26A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 60, _GiftCardTxnId);

        // [GIVEN] A second invoice of 140 for the rest of the order, without payment lines
        SecondInvoiceNo := 'SPFYPA-NC26B';
        InsertInvoice(SecondInvoiceNo, 140);

        // [WHEN] The second invoice's payment lines are built from a card authorization of 100 and a gift card sale of 100 of which 20 was refunded for goods of the first invoice, with no credit memo yet
        UpdatePaymentLines(false, InvoiceRecordId(SecondInvoiceNo), RefundedGiftCardJson(100, 100, 20));

        // [THEN] The gift card pays 20 and the card 100, so the second invoice stays 20 short until the credit memo is applied to it
        _Assert.AreEqual(20, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund no credit document booked yet must stay off the gift card.');
        _Assert.AreEqual(100, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay its whole authorization.');
    end;

    [Test]
    procedure GiftCardRefundOfInvoicedGoodsBeforeItsCreditMemo_TaskList_LeavesTheRefundOpen()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card refund for goods of the first invoice whose credit memo the refund import has not created yet stays subtracted, so a later invoice keeps the refund open until that credit memo settles it.
        Initialize();

        // [GIVEN] A first invoice of the order on which the gift card paid 60
        FirstInvoiceNo := 'SPFYPA-TL26A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 60, _GiftCardTxnId);

        // [GIVEN] A second invoice of 140 for the rest of the order, without payment lines
        SecondInvoiceNo := 'SPFYPA-TL26B';
        InsertInvoice(SecondInvoiceNo, 140);

        // [WHEN] The second invoice's payment lines are built from a card authorization of 100 and a gift card sale of 100 of which 20 was refunded for goods of the first invoice, with no credit memo yet
        UpdatePaymentLines(true, InvoiceRecordId(SecondInvoiceNo), RefundedGiftCardJson(100, 100, 20));

        // [THEN] The gift card pays 20 and the card 100, so the second invoice stays 20 short until the credit memo is applied to it
        _Assert.AreEqual(20, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund no credit document booked yet must stay off the gift card.');
        _Assert.AreEqual(100, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay its whole authorization.');
    end;

    [Test]
    procedure RefundedSaleLine_NcQueue_RemovedBeforeGiftCardIsSized()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the line of a fully refunded sale is removed before the gift card is sized, so the gift card gets the room that line held.
        Initialize();

        // [GIVEN] Invoice 100 carrying a card line of 100 for a card sale whose transaction sorts after the gift card's
        InvoiceNo := 'SPFYPA-NC6';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _CardSaleTxnId);

        // [WHEN] The payment lines are rebuilt from a gift card sale of 100 and the card sale of 100 refunded in full
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), GiftCardAndRefundedCardSaleJson(100, 100));

        // [THEN] The refunded card line is gone and the gift card pays the invoice
        _Assert.AreEqual(0, InvoiceLineCount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A fully refunded sale must not keep its line.');
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card must be sized after the refunded line is gone.');
    end;

    [Test]
    procedure RefundedSaleLine_TaskList_RemovedBeforeGiftCardIsSized()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, the line of a fully refunded sale is removed before the gift card is sized, so the gift card gets the room that line held.
        Initialize();

        // [GIVEN] Invoice 100 carrying a card line of 100 for a card sale whose transaction sorts after the gift card's
        InvoiceNo := 'SPFYPA-TL6';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _CardSaleTxnId);

        // [WHEN] The payment lines are rebuilt from a gift card sale of 100 and the card sale of 100 refunded in full
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), GiftCardAndRefundedCardSaleJson(100, 100));

        // [THEN] The refunded card line is gone and the gift card pays the invoice
        _Assert.AreEqual(0, InvoiceLineCount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A fully refunded sale must not keep its line.');
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card must be sized after the refunded line is gone.');
    end;

    [Test]
    procedure PostedLineOfRefundedGiftCard_NcQueue_IsKept()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a posted payment line stays on the invoice when its transaction was refunded afterwards, because its money is already booked.
        Initialize();

        // [GIVEN] Invoice 100 carrying a posted voucher line of 100 for the gift card
        InvoiceNo := 'SPFYPA-NC7';
        InsertInvoice(InvoiceNo, 100);
        MarkPosted(AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));

        // [WHEN] The payment lines are rebuilt from a gift card sale of 300 refunded in full
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), FullyRefundedGiftCardJson(300));

        // [THEN] The posted voucher line is still on the invoice
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A posted payment line must never be deleted from the invoice.');
    end;

    [Test]
    procedure PostedLineOfRefundedGiftCard_TaskList_IsKept()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a posted payment line stays on the invoice when its transaction was refunded afterwards, because its money is already booked.
        Initialize();

        // [GIVEN] Invoice 100 carrying a posted voucher line of 100 for the gift card
        InvoiceNo := 'SPFYPA-TL7';
        InsertInvoice(InvoiceNo, 100);
        MarkPosted(AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));

        // [WHEN] The payment lines are rebuilt from a gift card sale of 300 refunded in full
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), FullyRefundedGiftCardJson(300));

        // [THEN] The posted voucher line is still on the invoice
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A posted payment line must never be deleted from the invoice.');
    end;

    [Test]
    procedure CardLineTheGiftCardCovers_NcQueue_TrimmedToZero()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an uncaptured card line the gift card line already covers is cut to zero, so the invoice's payment lines add up to its total again.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and an uncaptured card line of 59.95, as on the production invoice
        InvoiceNo := 'SPFYPA-NC8';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line is cut to zero and the voucher line is left as it was
        _Assert.AreEqual(0, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'An uncaptured card line must be cut to what the invoice leaves for it.');
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'Money Shopify already took is never cut.');
    end;

    [Test]
    procedure CardLineTheGiftCardCovers_TaskList_TrimmedToZero()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, an uncaptured card line the gift card line already covers is cut to zero, so the invoice's payment lines add up to its total again.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and an uncaptured card line of 59.95, as on the production invoice
        InvoiceNo := 'SPFYPA-TL8';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line is cut to zero and the voucher line is left as it was
        _Assert.AreEqual(0, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'An uncaptured card line must be cut to what the invoice leaves for it.');
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'Money Shopify already took is never cut.');
    end;

    [Test]
    procedure CapturedCardLine_NcQueue_IsNotTrimmed()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A card line already captured keeps its amount even when the invoice's payment lines add up to more than its total, since the money has been taken.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a captured card line of 59.95
        InvoiceNo := 'SPFYPA-NC9';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        CardPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);
        CardPaymentLine."Date Captured" := WorkDate();
        CardPaymentLine.Modify();

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The captured card line keeps its 59.95
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A captured line must not be cut, its money has already been taken.');
    end;

    [Test]
    procedure StaleCardLineOnReducedOrder_NcQueue_TrimmedToZero()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a sales order whose total dropped below its gift card has its uncaptured card line cut to zero when its payment lines are refreshed for posting.
        Initialize();

        // [GIVEN] Sales order 59.95 still carrying the order import's voucher line of 300 and card line of 209.92
        OrderNo := 'SPFYPA-SO1';
        InsertOrder(OrderNo, 59.95);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 300, _GiftCardTxnId);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 209.92, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, OrderRecordId(OrderNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line is cut to zero, in the store currency too, and the voucher line is left for the voucher module to apply on release
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must not pay any part of an order the gift card covers.');
        _Assert.AreEqual(0, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The store-currency amount must follow the amount.');
        _Assert.AreEqual(300, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line is applied by the voucher module, not cut here.');
    end;

    [Test]
    procedure StaleCardLineOnReducedOrder_TaskList_TrimmedToZero()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a sales order whose total dropped below its gift card has its uncaptured card line cut to zero when its payment lines are refreshed.
        Initialize();

        // [GIVEN] Sales order 59.95 still carrying the order import's voucher line of 300 and card line of 209.92
        OrderNo := 'SPFYPA-SO2';
        InsertOrder(OrderNo, 59.95);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 300, _GiftCardTxnId);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 209.92, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, OrderRecordId(OrderNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line is cut to zero, in the store currency too, and the voucher line is left for the voucher module to apply on release
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must not pay any part of an order the gift card covers.');
        _Assert.AreEqual(0, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The store-currency amount must follow the amount.');
        _Assert.AreEqual(300, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line is applied by the voucher module, not cut here.');
    end;

    [Test]
    procedure TrimmedCardLineOnGrownOrder_NcQueue_GrowsBackToWhatIsMissing()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a card line cut down earlier grows back, up to what was authorized, when the sales order's total grows again.
        Initialize();

        // [GIVEN] Sales order 130 carrying a voucher line of 40 and a card line cut to 0 from an authorization of 100, 75 in the store currency
        OrderNo := 'SPFYPA-SO3';
        InsertOrder(OrderNo, 130);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 40, _GiftCardTxnId);
        CardPaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);
        CardPaymentLine."Requested Amt. (Store Curr.)" := 75;
        CardPaymentLine.Modify();
        CutToZero(CardPaymentLine);

        // [WHEN] The payment lines are refreshed from a card authorization of 100 and a gift card sale of 40
        UpdatePaymentLines(false, OrderRecordId(OrderNo), CardAndGiftCardJson(100, 40));

        // [THEN] The card line pays the 90 the voucher leaves, 67.50 in the store currency at the authorization's own rate
        _Assert.AreEqual(90, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line cut earlier must grow back to what the order is missing.');
        _Assert.AreEqual(67.5, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The store-currency amount must follow the amount at the authorization rate.');
    end;

    [Test]
    procedure TrimmedCardLineOnGrownOrder_TaskList_GrowsBackToWhatIsMissing()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a card line cut down earlier grows back, up to what was authorized, when the sales order's total grows again.
        Initialize();

        // [GIVEN] Sales order 130 carrying a voucher line of 40 and a card line cut to 0 from an authorization of 100, 75 in the store currency
        OrderNo := 'SPFYPA-SO4';
        InsertOrder(OrderNo, 130);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 40, _GiftCardTxnId);
        CardPaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);
        CardPaymentLine."Requested Amt. (Store Curr.)" := 75;
        CardPaymentLine.Modify();
        CutToZero(CardPaymentLine);

        // [WHEN] The payment lines are refreshed from a card authorization of 100 and a gift card sale of 40
        UpdatePaymentLines(true, OrderRecordId(OrderNo), CardAndGiftCardJson(100, 40));

        // [THEN] The card line pays the 90 the voucher leaves, 67.50 in the store currency at the authorization's own rate
        _Assert.AreEqual(90, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line cut earlier must grow back to what the order is missing.');
        _Assert.AreEqual(67.5, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The store-currency amount must follow the amount at the authorization rate.');
    end;

    [Test]
    procedure PartlyInvoicedOrder_NcQueue_CardDoesNotGrowByTheInvoicedPart()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a sales order already invoiced in part only has to cover what is not invoiced yet, so its card line does not grow by the invoiced part.
        Initialize();

        // [GIVEN] Sales order 300, of which 150 is already on a posted invoice, carrying the gift card's remaining voucher line of 150 and a card line cut to 0 from an authorization of 209.92
        OrderNo := 'SPFYPA-SO5';
        InsertOrder(OrderNo, 300);
        InsertInvoiceForOrder('SPFYPA-SO5I', OrderNo, 150);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 150, _GiftCardTxnId);
        CutToZero(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 209.92, _AuthorizationTxnId));

        // [WHEN] The payment lines are refreshed from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, OrderRecordId(OrderNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line stays at 0, since the voucher line covers what is not invoiced
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The invoiced part of the order must not be paid again by the card.');
    end;

    [Test]
    procedure PartlyInvoicedOrder_TaskList_CardDoesNotGrowByTheInvoicedPart()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a sales order already invoiced in part only has to cover what is not invoiced yet, so its card line does not grow by the invoiced part.
        Initialize();

        // [GIVEN] Sales order 300, of which 150 is already on a posted invoice, carrying the gift card's remaining voucher line of 150 and a card line cut to 0 from an authorization of 209.92
        OrderNo := 'SPFYPA-SO6';
        InsertOrder(OrderNo, 300);
        InsertInvoiceForOrder('SPFYPA-SO6I', OrderNo, 150);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 150, _GiftCardTxnId);
        CutToZero(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 209.92, _AuthorizationTxnId));

        // [WHEN] The payment lines are refreshed from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, OrderRecordId(OrderNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The card line stays at 0, since the voucher line covers what is not invoiced
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The invoiced part of the order must not be paid again by the card.');
    end;

    [Test]
    procedure SettledCardSaleLine_NcQueue_IsNotCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a card line of a sale Shopify already settled keeps its amount, since the money has been taken.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a card line of 59.95 for a card sale
        InvoiceNo := 'SPFYPA-NC11';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _CardSaleTxnId);

        // [WHEN] The payment lines are rebuilt from a gift card sale of 300 and the card sale of 59.95
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), GiftCardAndCardSaleJson(300, 59.95));

        // [THEN] The card sale line keeps its 59.95
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A line of money Shopify has already taken must not be cut.');
    end;

    [Test]
    procedure SettledCardSaleLine_TaskList_IsNotCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a card line of a sale Shopify already settled keeps its amount, since the money has been taken.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a card line of 59.95 for a card sale
        InvoiceNo := 'SPFYPA-TL11';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _CardSaleTxnId);

        // [WHEN] The payment lines are rebuilt from a gift card sale of 300 and the card sale of 59.95
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), GiftCardAndCardSaleJson(300, 59.95));

        // [THEN] The card sale line keeps its 59.95
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A line of money Shopify has already taken must not be cut.');
    end;

    [Test]
    procedure AuthorizationCapturedInShopify_NcQueue_LineIsNotCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a card line whose authorization Shopify reports as fully captured keeps its amount, even before BC has marked the line captured.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a card line of 59.95 that BC has not marked captured
        InvoiceNo := 'SPFYPA-NC12';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 with nothing left unsettled and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CapturedCardAndGiftCardJson(209.92, 300));

        // [THEN] The card line keeps its 59.95
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A line of an authorization Shopify has already captured must not be cut.');
    end;

    [Test]
    procedure AuthorizationCapturedInShopify_TaskList_LineIsNotCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a card line whose authorization Shopify reports as fully captured keeps its amount, even before BC has marked the line captured.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a card line of 59.95 that BC has not marked captured
        InvoiceNo := 'SPFYPA-TL12';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 with nothing left unsettled and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CapturedCardAndGiftCardJson(209.92, 300));

        // [THEN] The card line keeps its 59.95
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A line of an authorization Shopify has already captured must not be cut.');
    end;

    [Test]
    procedure GiftCardMissingNextToOpenCardLine_NcQueue_TakesTheCardsRoom()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card missing from an invoice whose open card line already takes the whole total gets its share, and the card line is cut to make room.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying only an uncaptured card line of 59.95, as the rebuild left invoices before this fix
        InvoiceNo := 'SPFYPA-NC13';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The gift card pays the 59.95 and the card line is cut to zero
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'Money Shopify already took from the gift card must get its line.');
        _Assert.AreEqual(0, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must give up the room the gift card takes.');
    end;

    [Test]
    procedure GiftCardMissingNextToOpenCardLine_TaskList_TakesTheCardsRoom()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card missing from an invoice whose open card line already takes the whole total gets its share, and the card line is cut to make room.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying only an uncaptured card line of 59.95, as the rebuild left invoices before this fix
        InvoiceNo := 'SPFYPA-TL13';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The gift card pays the 59.95 and the card line is cut to zero
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'Money Shopify already took from the gift card must get its line.');
        _Assert.AreEqual(0, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must give up the room the gift card takes.');
    end;

    [Test]
    procedure PartlyCapturedAuthorization_NcQueue_GrowsOnlyToWhatIsUnsettled()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a card line grows back only up to what Shopify still holds unsettled on its authorization, not up to the authorized amount.
        Initialize();

        // [GIVEN] Sales order 100 carrying a card line cut to 60 from an authorization of 100
        OrderNo := 'SPFYPA-SO7';
        InsertOrder(OrderNo, 100);
        SetAmount(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId), 60);

        // [WHEN] The payment lines are refreshed from the authorization of 100, of which Shopify reports 70 unsettled
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyCapturedCardJson(100, 70));

        // [THEN] The card line grows to 70
        _Assert.AreEqual(70, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line must not grow beyond what the authorization still holds.');
    end;

    [Test]
    procedure PartlyCapturedAuthorization_TaskList_GrowsOnlyToWhatIsUnsettled()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a card line grows back only up to what Shopify still holds unsettled on its authorization, not up to the authorized amount.
        Initialize();

        // [GIVEN] Sales order 100 carrying a card line cut to 60 from an authorization of 100
        OrderNo := 'SPFYPA-SO8';
        InsertOrder(OrderNo, 100);
        SetAmount(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId), 60);

        // [WHEN] The payment lines are refreshed from the authorization of 100, of which Shopify reports 70 unsettled
        UpdatePaymentLines(true, OrderRecordId(OrderNo), PartlyCapturedCardJson(100, 70));

        // [THEN] The card line grows to 70
        _Assert.AreEqual(70, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line must not grow beyond what the authorization still holds.');
    end;

    [Test]
    procedure CapturedAuthorizationSortingLater_NcQueue_IsBookedBeforeTheOpenOne()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an authorization Shopify already captured is booked before one it still holds open, though the open one's transaction sorts first.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-NC14';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from an open authorization of 100 and a later authorization of 60 that Shopify reports as captured
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), OpenAndCapturedAuthorizationsJson(100, 60));

        // [THEN] The captured authorization keeps its 60 and the open one gets the 40 left
        _Assert.AreEqual(60, InvoiceLineAmountForTransaction(InvoiceNo, _CapturedAuthorizationTxnId), 'Money Shopify has already captured must be booked first.');
        _Assert.AreEqual(40, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The open authorization gets only what the captured one leaves.');
    end;

    [Test]
    procedure NewLineOfPartlyCapturedAuthorization_NcQueue_TakesOnlyWhatIsUnsettled()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a new card line for an authorization partly captured in Shopify is no larger than what Shopify still holds unsettled.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-NC15';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from an authorization of 100 of which Shopify reports 40 unsettled
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), PartlyCapturedCardJson(100, 40));

        // [THEN] The card line is 40
        _Assert.AreEqual(40, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line must never be larger than what its authorization still holds.');
    end;

    [Test]
    procedure CapturedAuthorizationSortingLater_TaskList_IsBookedBeforeTheOpenOne()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, an authorization Shopify already captured is booked before one it still holds open, though the open one's transaction sorts first.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-TL14';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from an open authorization of 100 and a later authorization of 60 that Shopify reports as captured
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), OpenAndCapturedAuthorizationsJson(100, 60));

        // [THEN] The captured authorization keeps its 60 and the open one gets the 40 left
        _Assert.AreEqual(60, InvoiceLineAmountForTransaction(InvoiceNo, _CapturedAuthorizationTxnId), 'Money Shopify has already captured must be booked first.');
        _Assert.AreEqual(40, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The open authorization gets only what the captured one leaves.');
    end;

    [Test]
    procedure NewLineOfPartlyCapturedAuthorization_TaskList_TakesOnlyWhatIsUnsettled()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a new card line for an authorization partly captured in Shopify is no larger than what Shopify still holds unsettled.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-TL15';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from an authorization of 100 of which Shopify reports 40 unsettled
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), PartlyCapturedCardJson(100, 40));

        // [THEN] The card line is 40
        _Assert.AreEqual(40, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line must never be larger than what its authorization still holds.');
    end;

    [Test]
    procedure VoidedAuthorization_NcQueue_IsNotBookedAsTaken()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an authorization with nothing unsettled and nothing captured from it (voided or expired) is not booked as money taken, so the open authorization pays.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-NC16';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from an open authorization of 100 and a voided authorization of 100
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), OpenAndVoidedAuthorizationsJson(100, 100));

        // [THEN] The open authorization pays the 100 and the voided one gets no line
        _Assert.AreEqual(100, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The open authorization must pay the invoice.');
        _Assert.AreEqual(0, InvoiceLineAmountForTransaction(InvoiceNo, TransactionId(6)), 'A voided authorization holds no money.');
    end;

    [Test]
    procedure CardLineAboveWhatShopifyHolds_NcQueue_IsCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an uncaptured card line larger than what Shopify still holds unsettled on its authorization is cut to that, so its capture can go through.
        Initialize();

        // [GIVEN] Invoice 100 carrying an uncaptured card line of 100
        InvoiceNo := 'SPFYPA-NC17';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from the authorization of 100, of which Shopify reports 40 unsettled
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), PartlyCapturedCardJson(100, 40));

        // [THEN] The card line is cut to 40
        _Assert.AreEqual(40, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line must never hold more than its authorization still holds.');
    end;

    [Test]
    procedure VoidedAuthorization_TaskList_IsNotBookedAsTaken()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, an authorization with nothing unsettled and nothing captured from it (voided or expired) is not booked as money taken, so the open authorization pays.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-TL16';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from an open authorization of 100 and a voided authorization of 100
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), OpenAndVoidedAuthorizationsJson(100, 100));

        // [THEN] The open authorization pays the 100 and the voided one gets no line
        _Assert.AreEqual(100, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The open authorization must pay the invoice.');
        _Assert.AreEqual(0, InvoiceLineAmountForTransaction(InvoiceNo, TransactionId(6)), 'A voided authorization holds no money.');
    end;

    [Test]
    procedure CardLineAboveWhatShopifyHolds_TaskList_IsCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, an uncaptured card line larger than what Shopify still holds unsettled on its authorization is cut to that, so its capture can go through.
        Initialize();

        // [GIVEN] Invoice 100 carrying an uncaptured card line of 100
        InvoiceNo := 'SPFYPA-TL17';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The payment lines are rebuilt from the authorization of 100, of which Shopify reports 40 unsettled
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), PartlyCapturedCardJson(100, 40));

        // [THEN] The card line is cut to 40
        _Assert.AreEqual(40, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A card line must never hold more than its authorization still holds.');
    end;

    [Test]
    procedure CapturedCardLine_TaskList_IsNotTrimmed()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a card line already captured keeps its amount even when the invoice's payment lines add up to more than its total, since the money has been taken.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a captured card line of 59.95
        InvoiceNo := 'SPFYPA-TL9';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        CardPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);
        CardPaymentLine."Date Captured" := WorkDate();
        CardPaymentLine.Modify();

        // [WHEN] The payment lines are rebuilt from a card authorization of 209.92 and a gift card sale of 300
        UpdatePaymentLines(true, InvoiceRecordId(InvoiceNo), CardAndGiftCardJson(209.92, 300));

        // [THEN] The captured card line keeps its 59.95
        _Assert.AreEqual(59.95, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A captured line must not be cut, its money has already been taken.');
    end;

    [Test]
    procedure TwoOpenCardLinesAboveInvoice_LastLineIsCutFirst()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] When two uncaptured card lines add up to more than the invoice, the last line is cut first and the first keeps its amount.
        Initialize();

        // [GIVEN] Invoice 100 carrying an uncaptured card line of 60 and, after it, another of 60
        InvoiceNo := 'SPFYPA-NC18';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 60, _AuthorizationTxnId);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 60, TransactionId(7));

        // [WHEN] The payment lines are rebuilt from the two authorizations of 60, both open
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), TwoOpenAuthorizationsJson(60, 60));

        // [THEN] The second line is cut to 40 and the first keeps 60
        _Assert.AreEqual(60, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The first card line keeps its amount.');
        _Assert.AreEqual(40, InvoiceLineAmountForTransaction(InvoiceNo, TransactionId(7)), 'The last card line is cut first.');
    end;

    [Test]
    procedure PostedAndRequestedCardLines_AreNotCut()
    var
        PostedPaymentLine: Record "NPR Magento Payment Line";
        RequestedPaymentLine: Record "NPR Magento Payment Line";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A posted card line and a card line whose capture was already requested keep their amounts; only an open line BC still controls is cut.
        Initialize();

        // [GIVEN] Invoice 100 carrying a posted card line of 60, a card line of 60 whose capture was requested, and an open card line of 60
        InvoiceNo := 'SPFYPA-NC19';
        InsertInvoice(InvoiceNo, 100);
        PostedPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 60, _AuthorizationTxnId);
        MarkPosted(PostedPaymentLine);
        RequestedPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 60, TransactionId(7));
        RequestedPaymentLine."Capture Requested" := true;
        RequestedPaymentLine.Modify();
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 60, TransactionId(8));

        // [WHEN] The payment lines are rebuilt from the three authorizations of 60, all open
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), ThreeOpenAuthorizationsJson(60));

        // [THEN] The open line is cut to 0 and the posted and requested lines keep 60
        _Assert.AreEqual(0, InvoiceLineAmountForTransaction(InvoiceNo, TransactionId(8)), 'The open card line gives way.');
        _Assert.AreEqual(60, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'A posted card line must not be cut.');
        _Assert.AreEqual(60, InvoiceLineAmountForTransaction(InvoiceNo, TransactionId(7)), 'A card line whose capture was requested must not be cut.');
    end;

    [Test]
    procedure OpenAuthorizationOnSecondInvoice_TakesOnlyWhatTheFirstLeft()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] A second invoice's new card line takes only what the first invoice left of the authorization.
        Initialize();

        // [GIVEN] A first invoice of the order carrying a card line of 60 for the authorization
        FirstInvoiceNo := 'SPFYPA-NC20A';
        InsertInvoice(FirstInvoiceNo, 60);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 60, _AuthorizationTxnId);

        // [GIVEN] A second invoice of 100 without payment lines
        SecondInvoiceNo := 'SPFYPA-NC20B';
        InsertInvoice(SecondInvoiceNo, 100);

        // [WHEN] The second invoice's payment lines are built from the authorization of 100, still all unsettled
        UpdatePaymentLines(false, InvoiceRecordId(SecondInvoiceNo), PartlyCapturedCardJson(100, 100));

        // [THEN] The card line on the second invoice is 40
        _Assert.AreEqual(40, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The authorization must not be counted again on a second invoice.');
    end;

    [Test]
    procedure FinalCaptureOnFirstInvoice_NcQueue_SecondInvoiceGetsNoCardLine()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, once the first invoice's capture was final and Shopify released the rest of the authorization, a second invoice gets no card line for money that was never taken.
        Initialize();

        // [GIVEN] A first invoice of the order carrying a card line of 40 for the authorization
        FirstInvoiceNo := 'SPFYPA-NC21A';
        InsertInvoice(FirstInvoiceNo, 40);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 40, _AuthorizationTxnId);

        // [GIVEN] A second invoice of 60 without payment lines
        SecondInvoiceNo := 'SPFYPA-NC21B';
        InsertInvoice(SecondInvoiceNo, 60);

        // [WHEN] The second invoice's payment lines are built from the authorization of 100, captured for 40 with nothing left unsettled
        UpdatePaymentLines(false, InvoiceRecordId(SecondInvoiceNo), FinallyCapturedAuthorizationJson(100, 40));

        // [THEN] The second invoice gets no card line
        _Assert.AreEqual(0, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'Money Shopify released must not be booked as paid.');
    end;

    [Test]
    procedure FinalCaptureOnFirstInvoice_TaskList_SecondInvoiceGetsNoCardLine()
    var
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, once the first invoice's capture was final and Shopify released the rest of the authorization, a second invoice gets no card line for money that was never taken.
        Initialize();

        // [GIVEN] A first invoice of the order carrying a card line of 40 for the authorization
        FirstInvoiceNo := 'SPFYPA-TL21A';
        InsertInvoice(FirstInvoiceNo, 40);
        AddInvoicePaymentLine(FirstInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 40, _AuthorizationTxnId);

        // [GIVEN] A second invoice of 60 without payment lines
        SecondInvoiceNo := 'SPFYPA-TL21B';
        InsertInvoice(SecondInvoiceNo, 60);

        // [WHEN] The second invoice's payment lines are built from the authorization of 100, captured for 40 with nothing left unsettled
        UpdatePaymentLines(true, InvoiceRecordId(SecondInvoiceNo), FinallyCapturedAuthorizationJson(100, 40));

        // [THEN] The second invoice gets no card line
        _Assert.AreEqual(0, InvoiceLinesAmount(SecondInvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'Money Shopify released must not be booked as paid.');
    end;

    [Test]
    procedure VoidedAuthorizationLine_IsCutAndTheOpenOnePays()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] An uncaptured card line of an authorization that was voided is cut to zero before the open authorization is sized, so the open one pays the invoice.
        Initialize();

        // [GIVEN] Invoice 100 carrying an uncaptured card line of 100 for an authorization that was later voided
        InvoiceNo := 'SPFYPA-NC22';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, TransactionId(6));

        // [WHEN] The payment lines are rebuilt from an open authorization of 100 and the voided authorization of 100
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), OpenAndVoidedAuthorizationsJson(100, 100));

        // [THEN] The voided authorization's line is cut to zero and the open one pays the 100
        _Assert.AreEqual(0, InvoiceLineAmountForTransaction(InvoiceNo, TransactionId(6)), 'A voided authorization holds no money.');
        _Assert.AreEqual(100, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The open authorization must pay the invoice.');
    end;

    [Test]
    procedure CardLineBeyondInvoice_CaptureIsRefused()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A card line the gift card line already covers is refused at capture, so the card is never charged beyond the invoice.
        Initialize();

        // [GIVEN] Invoice 59.95 carrying a voucher line of 59.95 and a card line of 59.95, as on the production invoice
        InvoiceNo := 'SPFYPA-G1';
        InsertInvoice(InvoiceNo, 59.95);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 59.95, _GiftCardTxnId);
        CardPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 59.95, _AuthorizationTxnId);

        // [WHEN] The capture checks the card line against the invoice
        asserterror SpfyPaymentGatewayHdlr.CheckCaptureWithinDocumentTotal(CardPaymentLine);

        // [THEN] The capture is refused
        _Assert.ExpectedError('The payment has not been captured.');
    end;

    [Test]
    procedure OrderCardLineBeyondWhatIsNotInvoiced_CaptureIsRefused()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On a sales order already invoiced in part, a card line is checked against what is not invoiced yet, so it is refused when the voucher line already covers that.
        Initialize();

        // [GIVEN] Sales order 300, of which 150 is on a posted invoice, carrying a voucher line of 150 and a card line of 100
        OrderNo := 'SPFYPA-SO9';
        InsertOrder(OrderNo, 300);
        InsertInvoiceForOrder('SPFYPA-SO9I', OrderNo, 150);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 150, _GiftCardTxnId);
        CardPaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The capture checks the card line against the order
        asserterror SpfyPaymentGatewayHdlr.CheckCaptureWithinDocumentTotal(CardPaymentLine);

        // [THEN] The capture is refused
        _Assert.ExpectedError('The payment has not been captured.');
    end;

    [Test]
    procedure CardLineWithinInvoice_CaptureIsAllowed()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A card line that pays exactly what the gift card line leaves of the invoice passes the capture check.
        Initialize();

        // [GIVEN] Invoice 400 carrying a voucher line of 300 and a card line of 100
        InvoiceNo := 'SPFYPA-G2';
        InsertInvoice(InvoiceNo, 400);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 300, _GiftCardTxnId);
        CardPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The capture checks the card line against the invoice
        SpfyPaymentGatewayHdlr.CheckCaptureWithinDocumentTotal(CardPaymentLine);

        // [THEN] No error is raised, so the capture goes ahead
    end;

    [Test]
    procedure PointsLineOnInvoice_CaptureIsAllowed()
    var
        CardPaymentLine: Record "NPR Magento Payment Line";
        PointsPaymentLine: Record "NPR Magento Payment Line";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A points payment line does not count against the invoice total at capture, as in the order posting's own payment check.
        Initialize();

        // [GIVEN] Invoice 100 carrying a points payment line of 50 and a card line of 100
        InvoiceNo := 'SPFYPA-G3';
        InsertInvoice(InvoiceNo, 100);
        PointsPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 50, _PointsTxnId);
        PointsPaymentLine."Points Payment" := true;
        PointsPaymentLine.Modify();
        CardPaymentLine := AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The capture checks the card line against the invoice
        SpfyPaymentGatewayHdlr.CheckCaptureWithinDocumentTotal(CardPaymentLine);

        // [THEN] No error is raised, so the capture goes ahead
    end;

    [Test]
    procedure AuthorizationCapturedInShopify_NcQueue_AmountEventsQueuedAtImport()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the NC task queue, an order whose authorization Shopify has already captured gets its order amount billing events when its payment lines are imported.
        Initialize();

        // [GIVEN] Sales order 100 with no payment lines yet
        OrderNo := 'SPFYPA-B1';
        InsertOrder(OrderNo, 100);
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are imported from a card authorization of 100 that Shopify has fully captured
        UpdatePaymentLines(false, OrderRecordId(OrderNo), FinallyCapturedAuthorizationJson(100, 100));

        // [THEN] The card line is saved as captured
        OrderCardLine(OrderNo, PaymentLine);
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'A line of an authorization Shopify has already captured must be saved as captured.');
        // [THEN] One presentment and one shop currency amount event are queued under the ids stored on the line
        LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT, 100);
        LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP, 100);
        _Assert.AreEqual(2, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A captured payment must be billed exactly once in each currency.');
    end;

    [Test]
    procedure AuthorizationCapturedInShopify_TaskList_AmountEventsQueuedAtImport()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the Shopify Task List, an order whose authorization Shopify has already captured gets its order amount billing events when its payment lines are imported.
        Initialize();

        // [GIVEN] Sales order 100 with no payment lines yet
        OrderNo := 'SPFYPA-B2';
        InsertOrder(OrderNo, 100);
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are imported from a card authorization of 100 that Shopify has fully captured
        UpdatePaymentLines(true, OrderRecordId(OrderNo), FinallyCapturedAuthorizationJson(100, 100));

        // [THEN] The card line is saved as captured
        OrderCardLine(OrderNo, PaymentLine);
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'A line of an authorization Shopify has already captured must be saved as captured.');
        // [THEN] One presentment and one shop currency amount event are queued under the ids stored on the line
        LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT, 100);
        LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP, 100);
        _Assert.AreEqual(2, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A captured payment must be billed exactly once in each currency.');
    end;

    [Test]
    procedure CapturedLineRefreshedAgain_NcQueue_NoSecondAmountEvent()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the NC task queue, refreshing the payment lines of an order already billed at capture queues no further order amount billing event.
        Initialize();

        // [GIVEN] Sales order 100 whose card line was imported from an authorization of 100 Shopify had already captured, and billed then
        OrderNo := 'SPFYPA-B3';
        InsertOrder(OrderNo, 100);
        UpdatePaymentLines(false, OrderRecordId(OrderNo), FinallyCapturedAuthorizationJson(100, 100));
        OrderCardLine(OrderNo, PaymentLine);
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'Precondition: the card line must have been imported as captured.');
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are refreshed from the same transactions again
        UpdatePaymentLines(false, OrderRecordId(OrderNo), FinallyCapturedAuthorizationJson(100, 100));

        // [THEN] No further order amount billing event is queued
        _Assert.AreEqual(0, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A payment already billed at capture must not be billed again by a later refresh.');
    end;

    [Test]
    procedure CapturedLineRefreshedAgain_TaskList_NoSecondAmountEvent()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the Shopify Task List, refreshing the payment lines of an order already billed at capture queues no further order amount billing event.
        Initialize();

        // [GIVEN] Sales order 100 whose card line was imported from an authorization of 100 Shopify had already captured, and billed then
        OrderNo := 'SPFYPA-B4';
        InsertOrder(OrderNo, 100);
        UpdatePaymentLines(true, OrderRecordId(OrderNo), FinallyCapturedAuthorizationJson(100, 100));
        OrderCardLine(OrderNo, PaymentLine);
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'Precondition: the card line must have been imported as captured.');
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are refreshed from the same transactions again
        UpdatePaymentLines(true, OrderRecordId(OrderNo), FinallyCapturedAuthorizationJson(100, 100));

        // [THEN] No further order amount billing event is queued
        _Assert.AreEqual(0, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A payment already billed at capture must not be billed again by a later refresh.');
    end;

    [Test]
    procedure OpenAuthorization_NcQueue_NoAmountEventAtImport()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the NC task queue, an order whose authorization Shopify still holds open is not billed when its payment lines are imported.
        Initialize();

        // [GIVEN] Sales order 100 with no payment lines yet
        OrderNo := 'SPFYPA-B5';
        InsertOrder(OrderNo, 100);
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are imported from a card authorization of 100 that Shopify has not captured
        UpdatePaymentLines(false, OrderRecordId(OrderNo), StrSubstNo('[%1]', AuthorizationJson(100)));

        // [THEN] The card line is not captured and nothing is billed
        OrderCardLine(OrderNo, PaymentLine);
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'An open authorization must not be marked captured.');
        _Assert.AreEqual(0, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A payment that is not captured must not be billed at import.');
    end;

    [Test]
    procedure OpenAuthorization_TaskList_NoAmountEventAtImport()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the Shopify Task List, an order whose authorization Shopify still holds open is not billed when its payment lines are imported.
        Initialize();

        // [GIVEN] Sales order 100 with no payment lines yet
        OrderNo := 'SPFYPA-B6';
        InsertOrder(OrderNo, 100);
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are imported from a card authorization of 100 that Shopify has not captured
        UpdatePaymentLines(true, OrderRecordId(OrderNo), StrSubstNo('[%1]', AuthorizationJson(100)));

        // [THEN] The card line is not captured and nothing is billed
        OrderCardLine(OrderNo, PaymentLine);
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'An open authorization must not be marked captured.');
        _Assert.AreEqual(0, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A payment that is not captured must not be billed at import.');
    end;

    [Test]
    procedure VoidedAuthorizationLine_NcQueue_IsNotBilledAtImport()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the NC task queue, a card line whose authorization has nothing unsettled and nothing captured from it (voided or expired) is neither saved as captured nor billed when the payment lines are refreshed, since Shopify took no money.
        Initialize();

        // [GIVEN] Sales order 100 carrying a card line of 100 whose capture was requested, for an authorization that was later voided
        OrderNo := 'SPFYPA-B7';
        InsertOrder(OrderNo, 100);
        PaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, TransactionId(6));
        PaymentLine."Capture Requested" := true;
        PaymentLine.Modify();
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are refreshed from the voided authorization
        UpdatePaymentLines(false, OrderRecordId(OrderNo), StrSubstNo('[%1]', AuthorizationJson(TransactionId(6), 100, 0)));

        // [THEN] The card line is not saved as captured and nothing is billed
        PaymentLine.Find();
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'A line of an authorization Shopify took no money from must not be saved as captured at import.');
        _Assert.AreEqual(0, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A line of an authorization Shopify took no money from must not be billed.');
    end;

    [Test]
    procedure VoidedAuthorizationLine_TaskList_IsNotBilledAtImport()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibBilling: Codeunit "NPR Library - Spfy Billing";
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] On the Shopify Task List, a card line whose authorization has nothing unsettled and nothing captured from it (voided or expired) is neither saved as captured nor billed when the payment lines are refreshed, since Shopify took no money.
        Initialize();

        // [GIVEN] Sales order 100 carrying a card line of 100 whose capture was requested, for an authorization that was later voided
        OrderNo := 'SPFYPA-B8';
        InsertOrder(OrderNo, 100);
        PaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, TransactionId(6));
        PaymentLine."Capture Requested" := true;
        PaymentLine.Modify();
        StartEntryNo := LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The payment lines are refreshed from the voided authorization
        UpdatePaymentLines(true, OrderRecordId(OrderNo), StrSubstNo('[%1]', AuthorizationJson(TransactionId(6), 100, 0)));

        // [THEN] The card line is not saved as captured and nothing is billed
        PaymentLine.Find();
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'A line of an authorization Shopify took no money from must not be saved as captured at import.');
        _Assert.AreEqual(0, LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A line of an authorization Shopify took no money from must not be billed.');
    end;

    [Test]
    procedure OrderEditedBelowGiftCard_NcQueue_GiftCardLineKeepsWhatShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a sales order edited in Shopify below its gift card payment, with the difference refunded to the gift card, keeps on its voucher line only what Shopify kept on the gift card, and the voucher reservation follows.
        Initialize();

        // [GIVEN] Sales order 16.50 still carrying the import's voucher line of 100, reserved on the voucher, and a card line of 649.10
        OrderNo := 'SPFYPA-SO20';
        InsertOrder(OrderNo, 16.5);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 649.10, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from a card authorization of 649.10, a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), RefundedGiftCardJson(649.10, 100, 83.5));

        // [THEN] The voucher line pays the 16.50 Shopify kept on the gift card and asks for no more, in the store currency too
        _Assert.AreEqual(16.5, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not keep money Shopify gave back to the gift card.');
        _Assert.AreEqual(16.5, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The release must not grow the voucher line back to the refunded amount.');
        _Assert.AreEqual(16.5, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The store-currency amount must follow the amount.');
        // [THEN] The voucher stays reserved for 16.50 only
        _Assert.AreEqual(16.5, OrderVoucherReservation(OrderNo), 'The voucher reservation must follow the voucher line.');
        // [THEN] The card pays nothing
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must not pay any part of an order the gift card covers.');
    end;

    [Test]
    procedure OrderEditedBelowGiftCard_TaskList_GiftCardLineKeepsWhatShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a sales order edited in Shopify below its gift card payment, with the difference refunded to the gift card, keeps on its voucher line only what Shopify kept on the gift card, and the voucher reservation follows.
        Initialize();

        // [GIVEN] Sales order 16.50 still carrying the import's voucher line of 100, reserved on the voucher, and a card line of 649.10
        OrderNo := 'SPFYPA-SO21';
        InsertOrder(OrderNo, 16.5);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 649.10, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from a card authorization of 649.10, a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(true, OrderRecordId(OrderNo), RefundedGiftCardJson(649.10, 100, 83.5));

        // [THEN] The voucher line pays the 16.50 Shopify kept on the gift card and asks for no more, in the store currency too
        _Assert.AreEqual(16.5, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not keep money Shopify gave back to the gift card.');
        _Assert.AreEqual(16.5, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The release must not grow the voucher line back to the refunded amount.');
        _Assert.AreEqual(16.5, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The store-currency amount must follow the amount.');
        // [THEN] The voucher stays reserved for 16.50 only
        _Assert.AreEqual(16.5, OrderVoucherReservation(OrderNo), 'The voucher reservation must follow the voucher line.');
        // [THEN] The card pays nothing
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must not pay any part of an order the gift card covers.');
    end;

    [Test]
    procedure OrderEditedBelowGiftCardInOtherStoreCurrency_NcQueue_StoreCurrencyAmountsFollowTheCut()
    var
        GiftCardPaymentLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line cut to what Shopify kept on the gift card keeps its store currency amounts at the line's own rate.
        Initialize();

        // [GIVEN] Sales order 16.50 carrying a voucher line of 100, reserved on the voucher, which is 75 in the store currency
        OrderNo := 'SPFYPA-SO30';
        InsertOrder(OrderNo, 16.5);
        GiftCardPaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId);
        GiftCardPaymentLine."Amount (Store Currency)" := 75;
        GiftCardPaymentLine."Requested Amt. (Store Curr.)" := 75;
        GiftCardPaymentLine.Modify();
        AddOrderVoucherReservation(GiftCardPaymentLine);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 83.5));

        // [THEN] The voucher line pays and asks for 16.50, which is 12.38 in the store currency
        _Assert.AreEqual(16.5, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not keep money Shopify gave back to the gift card.');
        _Assert.AreEqual(12.38, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The store currency amount must follow the cut at the line''s rate.');
        _Assert.AreEqual(12.38, OrderLinesRequestedStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The requested store currency amount must follow the cut at the line''s rate.');
    end;

    [Test]
    procedure GiftCardLineReducedAtReleaseThenRefunded_NcQueue_AsksForNoMoreThanShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line an earlier release already reduced asks, once cut for a gift card refund, for no more than Shopify kept on the gift card, so a later release cannot grow it back.
        Initialize();

        // [GIVEN] Sales order 16.50 carrying a voucher line of 100 that an earlier release reduced to 50
        OrderNo := 'SPFYPA-SO31';
        InsertOrder(OrderNo, 16.5);
        SetAmount(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId), 50);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 83.5));

        // [THEN] The voucher line pays and asks for 16.50
        _Assert.AreEqual(16.5, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not keep money Shopify gave back to the gift card.');
        _Assert.AreEqual(16.5, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not ask for more than Shopify kept.');
        // [THEN] The requested store currency amount follows at the rate of the requested amount, not of the reduced amount
        _Assert.AreEqual(16.5, OrderLinesRequestedStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The requested store currency amount must be scaled from the requested amount.');
    end;

    [Test]
    procedure GiftCardLineFromEcommerceDocumentRefunded_NcQueue_RequestedAmountsFollowTheCut()
    var
        GiftCardPaymentLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line the Ecommerce document created with a store currency amount but neither requested amount gets both requested amounts set in step when it is cut.
        Initialize();

        // [GIVEN] Sales order 16.50 carrying a voucher line of 100, 75 in the store currency, with no requested amount and no requested store currency amount
        OrderNo := 'SPFYPA-SO32';
        InsertOrder(OrderNo, 16.5);
        GiftCardPaymentLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId);
        GiftCardPaymentLine."Requested Amount" := 0;
        GiftCardPaymentLine."Amount (Store Currency)" := 75;
        GiftCardPaymentLine."Requested Amt. (Store Curr.)" := 0;
        GiftCardPaymentLine.Modify();
        AddOrderVoucherReservation(GiftCardPaymentLine);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 83.5));

        // [THEN] The voucher line pays and asks for 16.50, which is 12.38 in the store currency
        _Assert.AreEqual(16.5, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not keep money Shopify gave back to the gift card.');
        _Assert.AreEqual(16.5, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must ask for what it holds.');
        _Assert.AreEqual(12.38, OrderLinesStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The store currency amount must follow the cut at the line''s rate.');
        _Assert.AreEqual(12.38, OrderLinesRequestedStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The requested store currency amount must be set in step with the requested amount.');
    end;

    [Test]
    procedure GiftCardLineReducedAtReleaseBeforeTheRefund_NcQueue_AsksForNoMoreThanShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line a release already brought down to the order total asks, once Shopify refunded the rest of the gift card, for no more than Shopify kept, although nothing is cut.
        Initialize();

        // [GIVEN] Sales order 50 carrying a voucher line of 100 that a release reduced to 50, still asking for 100
        OrderNo := 'SPFYPA-SO42';
        InsertOrder(OrderNo, 50);
        SetAmount(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId), 50);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 50));

        // [THEN] The voucher line keeps paying 50 and asks for 50, in the store currency too
        _Assert.AreEqual(50, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line already fits the order.');
        _Assert.AreEqual(50, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'A later release must not grow the line beyond what Shopify kept on the gift card.');
        _Assert.AreEqual(50, OrderLinesRequestedStoreCurrencyAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The requested store currency amount must follow the requested amount.');
    end;

    [Test]
    procedure GiftCardRefundWithinWhatTheOrderInvoices_NcQueue_StaysOnTheLine()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card refund the order total still covers stays on the voucher line, since it is for goods the order invoices and their credit memo puts it back on the gift card.
        Initialize();

        // [GIVEN] Sales order 200 carrying a voucher line of 200
        OrderNo := 'SPFYPA-SO22';
        InsertOrder(OrderNo, 200);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 200, _GiftCardTxnId));

        // [WHEN] The payment lines are refreshed from a gift card sale of 200 and a refund of 100 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(200, 100));

        // [THEN] The voucher line and its reservation keep the 200, and the line still asks for its 200
        _Assert.AreEqual(200, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'A refund within what the order invoices must stay on the voucher line.');
        _Assert.AreEqual(200, OrderVoucherReservation(OrderNo), 'The voucher reservation must stay as it is.');
        _Assert.AreEqual(200, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'A line must keep asking for at least what it holds.');
    end;

    [Test]
    procedure GiftCardRefundBeyondTheExcess_NcQueue_CutsOnlyTheExcess()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line is cut only by what it holds beyond the order total, even when Shopify refunded more of the gift card, because the rest of the refund is for goods the order invoices.
        Initialize();

        // [GIVEN] Sales order 50 carrying a voucher line of 100
        OrderNo := 'SPFYPA-SO23';
        InsertOrder(OrderNo, 50);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 83.5));

        // [THEN] The voucher line and its reservation are cut to the order's 50
        _Assert.AreEqual(50, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must be cut by its excess only.');
        _Assert.AreEqual(50, OrderVoucherReservation(OrderNo), 'The voucher reservation must follow the voucher line.');
    end;

    [Test]
    procedure GiftCardRefundSmallerThanTheExcess_NcQueue_CutsOnlyWhatShopifyGaveBack()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line on an order its lines exceed by more than Shopify refunded of the gift card is cut only by the refund, never below what Shopify kept on the gift card.
        Initialize();

        // [GIVEN] Sales order 10 carrying a voucher line of 100
        OrderNo := 'SPFYPA-SO34';
        InsertOrder(OrderNo, 10);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 50 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 50));

        // [THEN] The voucher line and its reservation keep the 50 Shopify kept on the gift card
        _Assert.AreEqual(50, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not be cut below what Shopify kept on the gift card.');
        _Assert.AreEqual(50, OrderVoucherReservation(OrderNo), 'The voucher reservation must follow the voucher line.');
    end;

    [Test]
    procedure OpenCardLineNextToRefundedGiftCard_NcQueue_IsFittedInstead()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the card line of an open authorization gives way when an order's lines add up to more than its total, before any gift card refund is taken off the voucher line.
        Initialize();

        // [GIVEN] Sales order 250 carrying a voucher line of 200 and a card line of 100
        OrderNo := 'SPFYPA-SO24';
        InsertOrder(OrderNo, 250);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 200, _GiftCardTxnId));
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from a card authorization of 100, a gift card sale of 200 and a refund of 100 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), RefundedGiftCardJson(100, 200, 100));

        // [THEN] The voucher line keeps its 200 and the card line is fitted to the 50 left
        _Assert.AreEqual(200, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card refund must not be taken off while the card can give way.');
        _Assert.AreEqual(50, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay only what the voucher leaves.');
    end;

    [Test]
    procedure PartlyRefundedCardSaleOnReducedOrder_NcQueue_IsCutToWhatShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the card line of a sale Shopify partly refunded after the order was reduced keeps only what Shopify kept of the sale.
        Initialize();

        // [GIVEN] Sales order 70 carrying a card line of 100 for a card sale
        OrderNo := 'SPFYPA-SO25';
        InsertOrder(OrderNo, 70);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _CardSaleTxnId);

        // [WHEN] The payment lines are refreshed from the card sale of 100 and a refund of 30 to the card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedCardSaleJson(100, 30));

        // [THEN] The card line pays and asks for 70
        _Assert.AreEqual(70, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must not keep money Shopify gave back to the card.');
        _Assert.AreEqual(70, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must not ask for the refunded money again.');
    end;

    [Test]
    procedure FullyRefundedLineNextToPartlyRefundedGiftCard_NcQueue_GivesWayFirst()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the line of a sale Shopify refunded in full gives up its amount before a partly refunded gift card line is cut, so the gift card keeps what the order still needs from it.
        Initialize();

        // [GIVEN] Sales order 100 carrying a card line of 100 for a card sale and, after it, a voucher line of 100
        OrderNo := 'SPFYPA-SO26';
        InsertOrder(OrderNo, 100);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _CardSaleTxnId);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));

        // [WHEN] The payment lines are refreshed from the card sale of 100 refunded in full and a gift card sale of 100 with 50 refunded
        UpdatePaymentLines(false, OrderRecordId(OrderNo), FullyRefundedCardSaleAndPartlyRefundedGiftCardJson(100, 100, 50));

        // [THEN] The refunded card line is gone and the voucher line keeps its 100
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A fully refunded sale must not keep its line.');
        _Assert.AreEqual(100, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card must not give up room the refunded card line held.');
        _Assert.AreEqual(100, OrderVoucherReservation(OrderNo), 'The voucher reservation must stay as it is.');
    end;

    [Test]
    procedure RefundedCaptureOnReducedOrder_NcQueue_CardLineKeepsWhatShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the card line of an authorization Shopify captured and then partly refunded, after the order was reduced, keeps only what Shopify kept of the capture.
        Initialize();

        // [GIVEN] Sales order 70 carrying a card line of 100 for an authorization
        OrderNo := 'SPFYPA-SO28';
        InsertOrder(OrderNo, 70);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from the authorization of 100, captured in full, and a refund of 30 of that capture
        UpdatePaymentLines(false, OrderRecordId(OrderNo), RefundedCaptureJson(100, 30));

        // [THEN] The card line pays and asks for 70
        _Assert.AreEqual(70, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must not keep money Shopify gave back of the capture.');
        _Assert.AreEqual(70, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must not ask for the refunded money again.');
    end;

    [Test]
    procedure RefundedCaptureOnReducedOrder_TaskList_CardLineKeepsWhatShopifyKept()
    var
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, the card line of an authorization Shopify captured and then partly refunded, after the order was reduced, keeps only what Shopify kept of the capture.
        Initialize();

        // [GIVEN] Sales order 70 carrying a card line of 100 for an authorization
        OrderNo := 'SPFYPA-SO29';
        InsertOrder(OrderNo, 70);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from the authorization of 100, captured in full, and a refund of 30 of that capture
        UpdatePaymentLines(true, OrderRecordId(OrderNo), RefundedCaptureJson(100, 30));

        // [THEN] The card line pays and asks for 70
        _Assert.AreEqual(70, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must not keep money Shopify gave back of the capture.');
        _Assert.AreEqual(70, OrderLinesRequestedAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must not ask for the refunded money again.');
    end;

    [Test]
    procedure RefundedCaptureOnEmptyInvoice_NcQueue_NewLineTakesTheCapture()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a new card line on a posted invoice still takes what Shopify captured when part of the capture was refunded, since a refund of invoiced goods is settled by its credit memo.
        Initialize();

        // [GIVEN] Invoice 100 without payment lines
        InvoiceNo := 'SPFYPA-NC28';
        InsertInvoice(InvoiceNo, 100);

        // [WHEN] The payment lines are built from the authorization of 100, captured in full, and a refund of 30 of that capture
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), RefundedCaptureJson(100, 30));

        // [THEN] The card line pays the whole invoice
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'A refund of invoiced goods must be left to its credit memo.');
    end;

    [Test]
    procedure RefundedGiftCardLineOnPostedInvoice_NcQueue_IsNotCut()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card line on a posted invoice is not cut for a refund to the gift card, because its money is booked and a refund after posting goes through a credit memo.
        Initialize();

        // [GIVEN] Invoice 50 carrying a voucher line of 100
        InvoiceNo := 'SPFYPA-NC29';
        InsertInvoice(InvoiceNo, 50);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId);

        // [WHEN] The payment lines are rebuilt from a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, InvoiceRecordId(InvoiceNo), PartlyRefundedGiftCardJson(100, 83.5));

        // [THEN] The voucher line keeps its 100
        _Assert.AreEqual(100, InvoiceLinesAmount(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher), 'A posted invoice''s payment line must not be cut.');
    end;

    [Test]
    procedure RefundedGiftCardLineOnReturnOrder_NcQueue_IsNotCut()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SalesHeader: Record "Sales Header";
        ReturnOrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a payment line on a return order is not cut for a refund, because a credit document's lines are refunds themselves.
        Initialize();

        // [GIVEN] Return order 50 carrying a voucher line of 100
        ReturnOrderNo := 'SPFYPA-RO1';
        InsertSalesDocument(SalesHeader."Document Type"::"Return Order", ReturnOrderNo, 50);
        AddPaymentLine(Database::"Sales Header", Enum::"Sales Document Type"::"Return Order", ReturnOrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId);
        SalesHeader.Get(SalesHeader."Document Type"::"Return Order", ReturnOrderNo);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 83.50 to the gift card
        UpdatePaymentLines(false, SalesHeader.RecordId(), PartlyRefundedGiftCardJson(100, 83.5));

        // [THEN] The voucher line keeps its 100
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::"Return Order");
        PaymentLine.SetRange("Document No.", ReturnOrderNo);
        PaymentLine.CalcSums(Amount);
        _Assert.AreEqual(100, PaymentLine.Amount, 'A return order''s payment line must not be cut.');
    end;

    [Test]
    procedure OrderCreatedFromEcommerceDocumentWithoutRefunds_LinesStayAsTheyAre()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderNo: Code[20];
    begin
        // [SCENARIO] A sales order created from its Ecommerce document for an order Shopify has not refunded keeps its payment lines and voucher reservation as the document created them.
        Initialize();

        // [GIVEN] Sales order 749.10 created from the Ecommerce document with the gift card's 100, reserved on the voucher, and a card line of 649.10
        OrderNo := 'SPFYPA-SO33';
        InsertOrder(OrderNo, 749.1);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 649.10, _AuthorizationTxnId);
        // [GIVEN] The Shopify order's event log entry
        LogEntry."Store Code" := CopyStr(_StoreCodeLbl, 1, MaxStrLen(LogEntry."Store Code"));
        LogEntry."Shopify ID" := OrderNo;

        // [WHEN] The created order is refreshed from Shopify's order, whose transactions are a card authorization of 649.10 and a gift card sale of 100
        SpfyEcomSalesDocImport.RefreshCreatedOrderFromJson(OrderHeader(OrderNo), OrderResponseJson(CardAndGiftCardJson(649.10, 100)), LogEntry);

        // [THEN] The voucher line, its reservation and the card line are unchanged
        _Assert.AreEqual(100, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must stay as created.');
        _Assert.AreEqual(100, OrderVoucherReservation(OrderNo), 'The voucher reservation must stay as created.');
        _Assert.AreEqual(649.10, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card line must stay as created.');
    end;

    [Test]
    procedure OrderCreatedFromEcommerceDocument_GiftCardLineKeepsWhatShopifyKept()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderNo: Code[20];
    begin
        // [SCENARIO] A sales order created from its Ecommerce document for an order Shopify already edited below its gift card payment has the refund taken off its voucher line before it is posted.
        Initialize();

        // [GIVEN] Sales order 16.50 created from the Ecommerce document with the gift card's full 100, reserved on the voucher, and a card line of 649.10
        OrderNo := 'SPFYPA-SO27';
        InsertOrder(OrderNo, 16.5);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 100, _GiftCardTxnId));
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 649.10, _AuthorizationTxnId);
        // [GIVEN] The Shopify order's event log entry
        LogEntry."Store Code" := CopyStr(_StoreCodeLbl, 1, MaxStrLen(LogEntry."Store Code"));
        LogEntry."Shopify ID" := OrderNo;

        // [WHEN] The created order is refreshed from Shopify's order, whose transactions are a card authorization of 649.10, a gift card sale of 100 and a refund of 83.50 to the gift card
        SpfyEcomSalesDocImport.RefreshCreatedOrderFromJson(OrderHeader(OrderNo), OrderResponseJson(RefundedGiftCardJson(649.10, 100, 83.5)), LogEntry);

        // [THEN] The voucher line and its reservation are cut to 16.50 and the card pays nothing
        _Assert.AreEqual(16.5, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must not keep money Shopify gave back to the gift card.');
        _Assert.AreEqual(16.5, OrderVoucherReservation(OrderNo), 'The voucher reservation must follow the voucher line.');
        _Assert.AreEqual(0, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must not pay any part of an order the gift card covers.');
    end;

    [Test]
    procedure GiftCardOnTwoLinesRefunded_NcQueue_LinesTogetherKeepWhatShopifyKept()
    var
        CapturedLine: Record "NPR Magento Payment Line";
        RestLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a gift card paid on two voucher lines, one BC captured for virtual items and one for the rest, keeps on the two lines together only what Shopify kept on the gift card.
        Initialize();

        // [GIVEN] Sales order 30 carrying a captured voucher line of 30 and a voucher line of 70, both for the same gift card sale
        OrderNo := 'SPFYPA-SO35';
        InsertOrder(OrderNo, 30);
        CapturedLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 30, _GiftCardTxnId);
        MarkCaptured(CapturedLine);
        RestLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 70, _GiftCardTxnId);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 70 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 70));

        // [THEN] The voucher lines add up to the 30 Shopify kept: the captured line keeps its 30 and the other line pays nothing
        _Assert.AreEqual(30, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The lines of one gift card must not hold more than Shopify kept on it.');
        _Assert.AreEqual(30, LineAmount(CapturedLine), 'The captured voucher line must keep what was redeemed at capture.');
        _Assert.AreEqual(0, LineAmount(RestLine), 'The other voucher line must give up what Shopify gave back.');
    end;

    [Test]
    procedure GiftCardOnTwoLinesRefunded_TaskList_LinesTogetherKeepWhatShopifyKept()
    var
        CapturedLine: Record "NPR Magento Payment Line";
        RestLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a gift card paid on two voucher lines, one BC captured for virtual items and one for the rest, keeps on the two lines together only what Shopify kept on the gift card.
        Initialize();

        // [GIVEN] Sales order 30 carrying a captured voucher line of 30 and a voucher line of 70, both for the same gift card sale
        OrderNo := 'SPFYPA-SO43';
        InsertOrder(OrderNo, 30);
        CapturedLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 30, _GiftCardTxnId);
        MarkCaptured(CapturedLine);
        RestLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 70, _GiftCardTxnId);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 70 to the gift card
        UpdatePaymentLines(true, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 70));

        // [THEN] The voucher lines add up to the 30 Shopify kept: the captured line keeps its 30 and the other line pays nothing
        _Assert.AreEqual(30, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The lines of one gift card must not hold more than Shopify kept on it.');
        _Assert.AreEqual(30, LineAmount(CapturedLine), 'The captured voucher line must keep what was redeemed at capture.');
        _Assert.AreEqual(0, LineAmount(RestLine), 'The other voucher line must give up what Shopify gave back.');
    end;

    [Test]
    procedure CapturedGiftCardLineOnReducedOrder_NcQueue_IsNotCut()
    var
        CapturedLine: Record "NPR Magento Payment Line";
        RestLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a voucher line BC captured keeps its amount when the order shrinks below it, because the voucher was redeemed for it at capture; the refund of that part is left to a credit memo.
        Initialize();

        // [GIVEN] Sales order 15 carrying a captured voucher line of 30 and a voucher line of 70, both for the same gift card sale
        OrderNo := 'SPFYPA-SO36';
        InsertOrder(OrderNo, 15);
        CapturedLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 30, _GiftCardTxnId);
        MarkCaptured(CapturedLine);
        RestLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 70, _GiftCardTxnId);

        // [WHEN] The payment lines are refreshed from a gift card sale of 100 and a refund of 85 to the gift card
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyRefundedGiftCardJson(100, 85));

        // [THEN] The other voucher line pays nothing and the captured line keeps its 30
        _Assert.AreEqual(0, LineAmount(RestLine), 'The voucher line BC did not capture must give way first.');
        _Assert.AreEqual(30, LineAmount(CapturedLine), 'A captured voucher line must not be cut below what was redeemed from the voucher.');
    end;

    [Test]
    procedure RefundedCaptureOfOpenAuthorization_NcQueue_CapturedLineKeepsWhatShopifyKept()
    var
        CardLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a card line BC captured on an authorization Shopify still holds partly open keeps, after the order was reduced, only what Shopify kept of the capture.
        Initialize();

        // [GIVEN] Sales order 100 carrying a captured card line of 100 for an authorization and a voucher line of 50
        OrderNo := 'SPFYPA-SO37';
        InsertOrder(OrderNo, 100);
        CardLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);
        MarkCaptured(CardLine);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 50, _GiftCardTxnId));

        // [WHEN] The payment lines are refreshed from an authorization of 120 with 20 still open, a capture of 100, a refund of 50 of that capture and a gift card sale of 50
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyCapturedRefundedCardAndGiftCardJson(120, 20, 100, 50, 50));

        // [THEN] The card line keeps the 50 Shopify kept of the capture and the voucher line its 50
        _Assert.AreEqual(50, LineAmount(CardLine), 'A captured line must not keep money Shopify gave back of the capture.');
        _Assert.AreEqual(50, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The gift card Shopify kept in full must keep its line.');
    end;

    [Test]
    procedure CardLineMarkedCapturedWithoutAShopifyCapture_NcQueue_IsNotCut()
    var
        CardLine: Record "NPR Magento Payment Line";
        OrderNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a card line marked captured on an authorization Shopify reports no capture for keeps its amount, because nothing shows what Shopify took for it.
        Initialize();

        // [GIVEN] Sales order 50 carrying a card line of 100 marked captured
        OrderNo := 'SPFYPA-SO38';
        InsertOrder(OrderNo, 50);
        CardLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);
        MarkCaptured(CardLine);

        // [WHEN] The payment lines are refreshed from an open authorization of 100 with no capture
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyCapturedCardJson(100, 100));

        // [THEN] The card line keeps its 100
        _Assert.AreEqual(100, LineAmount(CardLine), 'A line marked captured without a capture in Shopify must be left as it is.');
    end;

    [Test]
    procedure PartlyInvoicedGiftCardRefundedOnReducedOrder_NcQueue_KeepsWhatTheOtherInvoicesLeft()
    var
        OrderNo: Code[20];
        InvoiceNo: Code[20];
        OpenRefundTxnId: Text[30];
    begin
        // [SCENARIO] On the NC task queue, a voucher line on a reduced order keeps what the gift card has left after its refunds and what another invoice took, with a refund a credit memo booked given back to it.
        Initialize();
        OpenRefundTxnId := TransactionId(16);

        // [GIVEN] A posted invoice that took 150 of the gift card, and a credit memo that booked a refund of 50
        InvoiceNo := 'SPFYPA-NC30';
        InsertInvoice(InvoiceNo, 150);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::Voucher, 150, _GiftCardTxnId);
        AddCreditMemoPaymentLine('SPFYPA-CM30', 50, _GiftCardRefundTxnId);
        // [GIVEN] Sales order 60 carrying a voucher line of the 150 the invoice left
        OrderNo := 'SPFYPA-SO39';
        InsertOrder(OrderNo, 60);
        AddOrderVoucherReservation(AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::Voucher, 150, _GiftCardTxnId));

        // [WHEN] The payment lines are refreshed from a gift card sale of 300, the refund of 50 the credit memo booked and a refund of 40 no credit document booked
        UpdatePaymentLines(false, OrderRecordId(OrderNo), GiftCardWithBookedAndOpenRefundJson(300, 50, OpenRefundTxnId, 40));

        // [THEN] The voucher line keeps 110: the 300 less the 150 invoiced, the 40 refund not booked yet, and nothing for the booked refund
        _Assert.AreEqual(110, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::Voucher), 'The line must keep what the gift card has left after other invoices and open refunds.');
        _Assert.AreEqual(110, OrderVoucherReservation(OrderNo), 'The voucher reservation must follow the voucher line.');
    end;

    [Test]
    procedure PartlyInvoicedCaptureRefundedOnReducedOrder_NcQueue_KeepsWhatTheOtherInvoicesLeft()
    var
        FirstCaptureTxnId: Text[30];
        OpenRefundTxnId: Text[30];
        SecondCaptureTxnId: Text[30];
        OrderNo: Code[20];
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, the card line of an authorization captured in two parts keeps, on a reduced order, what the captures have left after their refunds and what another invoice took, with a refund a credit memo booked given back to it.
        Initialize();
        FirstCaptureTxnId := TransactionId(17);
        SecondCaptureTxnId := TransactionId(18);
        OpenRefundTxnId := TransactionId(16);

        // [GIVEN] A posted invoice that took 150 of the authorization, and a credit memo that booked a refund of 50 of the first capture
        InvoiceNo := 'SPFYPA-NC31';
        InsertInvoice(InvoiceNo, 150);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 150, _AuthorizationTxnId);
        AddCreditMemoPaymentLine('SPFYPA-CM31', 50, _CardRefundTxnId);
        // [GIVEN] Sales order 60 carrying a card line of the 150 the invoice left
        OrderNo := 'SPFYPA-SO40';
        InsertOrder(OrderNo, 60);
        AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 150, _AuthorizationTxnId);

        // [WHEN] The payment lines are refreshed from an authorization of 300 captured as 200 and 100, the refund of 50 of the first capture the credit memo booked and a refund of 40 of the second no credit document booked
        UpdatePaymentLines(false, OrderRecordId(OrderNo), TwoCapturesWithBookedAndOpenRefundJson(FirstCaptureTxnId, 200, SecondCaptureTxnId, 100, 50, OpenRefundTxnId, 40));

        // [THEN] The card line keeps 110: the 300 captured less the 150 invoiced, the 40 refund not booked yet, and nothing for the booked refund
        _Assert.AreEqual(110, OrderLinesAmount(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method"), 'The line must keep what the captures have left after other invoices and open refunds.');
    end;

    [Test]
    procedure OpenAuthorizationWithUncapturedInvoiceLine_NcQueue_CapturedOrderLineKeepsItsCapture()
    var
        CardLine: Record "NPR Magento Payment Line";
        CaptureTxnId: Text[30];
        OrderNo: Code[20];
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, an invoice line of an authorization Shopify still holds open does not count against the captures until BC captured it, so a captured order line keeps what Shopify captured for it.
        Initialize();
        CaptureTxnId := TransactionId(19);

        // [GIVEN] A posted invoice carrying an uncaptured card line of 100 for the authorization
        InvoiceNo := 'SPFYPA-NC32';
        InsertInvoice(InvoiceNo, 100);
        AddInvoicePaymentLine(InvoiceNo, Enum::"NPR Magento Payment Type"::"Payment Method", 100, _AuthorizationTxnId);
        // [GIVEN] Sales order 40 carrying a captured card line of 200 for the same authorization
        OrderNo := 'SPFYPA-SO41';
        InsertOrder(OrderNo, 40);
        CardLine := AddOrderPaymentLine(OrderNo, Enum::"NPR Magento Payment Type"::"Payment Method", 200, _AuthorizationTxnId);
        MarkCaptured(CardLine);

        // [WHEN] The payment lines are refreshed from an authorization of 300 with 100 still open, a capture of 200 and a refund of 50 of that capture
        UpdatePaymentLines(false, OrderRecordId(OrderNo), PartlyCapturedRefundedJson(300, 100, CaptureTxnId, 200, 50));

        // [THEN] The card line keeps the 150 Shopify kept of its capture
        _Assert.AreEqual(150, LineAmount(CardLine), 'An uncaptured invoice line must not count against what Shopify captured.');
    end;

    [Test]
    procedure DirectGiftSaleRefundReducesExistingPayment()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
        PaymentId: Guid;
    begin
        // [SCENARIO] Reimport applies a gift refund once to the original payment.

        // [GIVEN] A gift payment of 35 and an order reduced to 25.
        InitializeDirectGift();
        InsertOrder('SPFYPA-GLREFUND', 35);
        SalesHeader.Get(SalesHeader."Document Type"::Order, 'SPFYPA-GLREFUND');
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(35), AccountNo);
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        PaymentId := PaymentLine.SystemId;
        _Assert.AreEqual(35, PaymentLine.Amount, 'Initial gift payment');

        SalesLine.Get(SalesHeader."Document Type", SalesHeader."No.", 10000);
        SalesLine.Amount := 25;
        SalesLine."Amount Including VAT" := 25;
        SalesLine.Modify();

        // [WHEN] The same refund of 10 is imported twice.
        ImportReceivedPayments(SalesHeader, PartlyRefundedGiftCardJson(35, 10), AccountNo);
        ImportReceivedPayments(SalesHeader, PartlyRefundedGiftCardJson(35, 10), AccountNo);

        // [THEN] The original line holds 25 for both the payment and the requested amount.
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        _Assert.AreEqual(PaymentId, PaymentLine.SystemId, 'Replay must update the original payment.');
        _Assert.AreEqual(25, PaymentLine.Amount, 'The refund must reduce the gift payment exactly once.');
        _Assert.AreEqual(25, PaymentLine."Requested Amount", 'Releasing the order must keep the net amount.');
    end;

    [Test]
    procedure DirectGiftCaptureAndCardAuthorizationAreAllocatedOnce()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibraryERM: Codeunit "Library - ERM";
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        AccountNo: Code[20];
        Transactions: Text;
    begin
        // [SCENARIO] A captured gift takes precedence over an open card authorization.

        // [GIVEN] An order for 100 with separate card and gift authorizations.
        InitializeDirectGift();
        InsertOrder('SPFYPA-GLCAPTURE', 100);
        SalesHeader.Get(SalesHeader."Document Type"::Order, 'SPFYPA-GLCAPTURE');
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        Transactions := '[' + AuthorizationJson(100) + ',' + AuthorizationJson(_CapturedAuthorizationTxnId, 35, 0) + ',' + GiftCaptureJson(35) + ']';

        // [WHEN] The gift capture of 35 is imported twice.
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);

        // [THEN] One settled gift line covers 35 and the card stays open for 65.
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        _Assert.AreEqual(PaymentLine."Payment Type"::"Payment Method", PaymentLine."Payment Type", 'Direct payments must support partial invoicing.');
        _Assert.AreEqual(_GiftCardId, PaymentLine."No.", 'Gift card reference');
        _Assert.AreEqual(_GiftCardTxnId, AssignedIDMgt.GetAssignedShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'The payment must reference the capture.');
        _Assert.AreEqual(35, PaymentLine.Amount, 'Gift capture amount');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'The gift amount is already captured.');
        _Assert.AreEqual('', PaymentLine."Payment Gateway Code", 'The gift amount must not be captured again.');
        PaymentLine.SetRange("Source Table No.");
        _Assert.AreEqual(2, PaymentLine.Count(), 'The gift authorization must not create another payment.');
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        PaymentLine.FindFirst();
        _Assert.AreEqual(65, PaymentLine.Amount, 'The card covers the remaining amount.');
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'The card authorization must stay open.');
    end;

    [Test]
    procedure GiftCaptureReplacesPreviousAuthorization()
    begin
        // [SCENARIO] A fully captured gift replaces its authorization.
        // [GIVEN] An order authorized for 35 on a gift card.
        // [WHEN] Shopify reports that the entire gift amount was captured.
        // [THEN] Only the settled payment of 35 remains.

        VerifyGiftCaptureReplacesAuthorization('SPFYPA-GLREPLAY', 0);
    end;

    [Test]
    procedure GiftCaptureReplacesOnlyItsOwnAuthorization()
    begin
        // [SCENARIO] A gift capture leaves an unrelated card authorization open.
        // [GIVEN] A gift authorization of 35 and a card authorization of 65.
        // [WHEN] Shopify reports that the entire gift amount was captured.
        // [THEN] The gift line is settled for 35 and the card retains 65.

        VerifyGiftCaptureReplacesAuthorization('SPFYPA-GLMIXREPLAY', 65);
    end;

    local procedure VerifyGiftCaptureReplacesAuthorization(OrderNo: Code[20]; CardAmount: Decimal)
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
        Transactions: Text;
        Card: Text;
    begin
        InitializeDirectGift();
        InsertOrder(OrderNo, 35 + CardAmount);
        SalesHeader.Get(SalesHeader."Document Type"::Order, OrderNo);
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        EnsureGiftPaymentMapping();

        if CardAmount > 0 then
            Card := ',' + AuthorizationJson(CardAmount);
        Transactions := '[' + GiftAuthorizationJson(35) + Card + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange("External Payment Gateway", 'gift_card');
        PaymentLine.FindFirst();
        _Assert.AreEqual(35, PaymentLine.Amount, 'Initial gift authorization');
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'The authorization starts open.');

        Transactions := '[' + GiftAuthorizationJson(0) + ',' + GiftCaptureJson(35) + Card + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);

        _Assert.IsTrue(PaymentLine.IsEmpty(), 'Remove the gateway line for the settled gift authorization.');
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        _Assert.AreEqual(35, PaymentLine.Amount, 'The captured amount belongs on the gift account.');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'The gift payment must not be captured again.');
        _Assert.AreEqual('', PaymentLine."Payment Gateway Code", 'No gateway on a settled gift payment.');
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        if CardAmount = 0 then
            _Assert.IsTrue(PaymentLine.IsEmpty(), 'No card authorization expected.')
        else begin
            _Assert.AreEqual(1, PaymentLine.Count(), 'Keep the unrelated authorization.');
            PaymentLine.FindFirst();
            _Assert.AreEqual(CardAmount, PaymentLine.Amount, 'Ordinary card amount');
            _Assert.AreEqual(0D, PaymentLine."Date Captured", 'The card is still open.');
        end;
    end;

    local procedure EnsureGiftPaymentMapping()
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
        GiftPaymentType: Text[50];
    begin
        GiftPaymentType := CopyStr(LowerCase(_StoreCodeLbl + '_gift_card'), 1, MaxStrLen(GiftPaymentType));
        if not PaymentMapping.Get('Shopify', GiftPaymentType) then begin
            PaymentMapping.Get('Shopify', LowerCase(_StoreCodeLbl + '_' + _GatewayLbl));
            PaymentMapping."External Payment Type" := GiftPaymentType;
            PaymentMapping.Insert();
        end;
    end;

    local procedure GiftAuthorizationJson(UnsettledAmount: Decimal): Text
    begin
        exit(AuthorizationJson(_CapturedAuthorizationTxnId, 35, UnsettledAmount).Replace(_GatewayLbl, 'gift_card'));
    end;

    [Test]
    procedure CardOnlyImportDoesNotRequireGiftAccount()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        // [SCENARIO] An ordinary card order can be imported without gift card setup.

        // [GIVEN] An order for 100 with no gift redemption account.
        Initialize();
        InsertOrder('SPFYPA-CARDONLY', 100);
        SalesHeader.Get(SalesHeader."Document Type"::Order, 'SPFYPA-CARDONLY');

        // [WHEN] A card authorization covers the entire order.
        ImportReceivedPayments(SalesHeader, '[' + AuthorizationJson(100) + ']', '');

        // [THEN] The card payment retains the full 100.
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        PaymentLine.FindFirst();
        _Assert.AreEqual(100, PaymentLine.Amount, 'The ordinary card covers the order.');
    end;

    [Test]
    procedure DirectImportRequiresGiftAccountForRedemption()
    var
        SalesHeader: Record "Sales Header";
    begin
        // [SCENARIO] A native gift payment requires a redemption account.

        // [GIVEN] An order without a configured redemption account.
        InitializeDirectGift();
        InsertOrder('SPFYPA-NOACCOUNT', 100);
        SalesHeader.Get(SalesHeader."Document Type"::Order, 'SPFYPA-NOACCOUNT');

        // [WHEN] The import includes a gift payment and a card authorization.
        asserterror ImportReceivedPayments(SalesHeader, '[' + AuthorizationJson(65) + ',' + GiftCardSaleJson(35) + ']', '');

        // [THEN] The error identifies the missing redemption account.
        _Assert.ExpectedError('gift card redemption account');
    end;

    [Test]
    procedure GiftCaptureRefundPreservesCardCaptureOnSameAuthorization()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
        Transactions: Text;
    begin
        // [SCENARIO] A refund affects only the gift capture of a shared authorization.

        // [GIVEN] One authorization covers a card capture of 65 and a gift capture of 35.
        InitializeDirectGift();
        InsertOrder('SPFYPA-GLSHARED', 90);
        SalesHeader.Get(SalesHeader."Document Type"::Order, 'SPFYPA-GLSHARED');
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 0) + ',' + GiftCaptureJson(35) + ',' +
            CaptureJson(TransactionId(14), _CapturedAuthorizationTxnId, 65) + ',' + RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', 10) + ']';

        // [WHEN] The import is repeated after a gift refund of 10.
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);

        // [THEN] The gift payment falls to 25 and the card retains 65.
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        _Assert.AreEqual(25, PaymentLine.Amount, 'Only the gift capture is refunded.');
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        _Assert.AreEqual(1, PaymentLine.Count(), 'Keep one payment for the ordinary capture.');
        PaymentLine.FindFirst();
        _Assert.AreEqual(65, PaymentLine.Amount, 'The card capture must not include the gift amount.');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'The card capture is already settled.');
    end;

    [Test]
    procedure ReimportSplitsExistingAuthorizationWithGiftCapture()
    begin
        // [SCENARIO] A shared authorization splits into card and gift captures.
        // [GIVEN] An order originally authorized for 100 on one card.
        // [WHEN] Shopify reports captures of 65 by card and 35 by gift card.
        // [THEN] The invoice debits 65 to the card account and 35 to the gift account.

        VerifyMixedPaymentReimport(true, 0);
    end;

    [Test]
    procedure ReimportSplitsExistingAuthorizationWithGiftSale()
    begin
        // [SCENARIO] A separate gift sale reduces the original card authorization.
        // [GIVEN] An order originally authorized for 100 on one card.
        // [WHEN] Shopify reports a card capture of 65 and a separate gift sale of 35.
        // [THEN] The invoice debits 65 to the card account and 35 to the gift account.

        VerifyMixedPaymentReimport(false, 0);
    end;

    [Test]
    procedure ReimportSplitsExistingAuthorizationWithRefundedGiftCapture()
    begin
        // [SCENARIO] A refunded gift capture keeps the card share intact.
        // [GIVEN] An order originally authorized for 100 on one card.
        // [WHEN] Shopify reports a card capture of 65 and a gift capture of 35 with a refund of 10.
        // [THEN] The invoice debits 65 to the card account and 25 to the gift account.

        VerifyMixedPaymentReimport(true, 10);
    end;

    local procedure VerifyMixedPaymentReimport(SharedAuthorization: Boolean; GiftRefund: Decimal)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentMethod: Record "Payment Method";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
        CardLineId: Guid;
        GiftTransaction: Text;
        Transactions: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        ImportReceivedPayments(SalesHeader, '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 100) + ']', AccountNo);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.FindFirst();
        CardLineId := PaymentLine.SystemId;
        _Assert.AreEqual(100, PaymentLine.Amount, 'The initial authorization covers the order.');
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'The authorization is still open.');

        if SharedAuthorization then
            GiftTransaction := GiftCaptureJson(35)
        else
            GiftTransaction := GiftCardSaleJson(35);
        if GiftRefund > 0 then begin
            SalesLine.Validate("Unit Price", (100 - GiftRefund) / SalesLine.Quantity);
            SalesLine.Modify(true);
            GiftTransaction += ',' + RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', GiftRefund);
        end;
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 0) + ',' +
            CaptureJson(TransactionId(14), _CapturedAuthorizationTxnId, 65) + ',' + GiftTransaction + ']';

        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        PaymentLine.GetBySystemId(CardLineId);
        _Assert.AreEqual(65, PaymentLine.Amount, 'The card line must match the actual card capture.');
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);

        _Assert.AreEqual(2, PaymentLine.Count(), 'Replay must keep exactly one card line and one gift line.');
        PaymentLine.GetBySystemId(CardLineId);
        _Assert.AreEqual(65, PaymentLine.Amount, 'Replay must preserve the card capture.');
        _Assert.AreEqual(65, PaymentLine."Requested Amount", 'Release must not restore the initial authorization.');
        _Assert.AreEqual(65, PaymentLine."Amount (Store Currency)", 'Store amount must follow the card capture.');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'The card payment is settled.');
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        _Assert.AreEqual(35 - GiftRefund, PaymentLine.Amount, 'Only the gift payment absorbs the gift refund.');

        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        PaymentMethod.Get('SPFYPMT');
        AssertPaymentDebit(InvoiceNo, PaymentMethod."Bal. Account No.", 65);
        AssertPaymentDebit(InvoiceNo, AccountNo, 35 - GiftRefund);
    end;

    [Test]
    procedure GiftReplayRejectsChangedRedemptionAccount()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
        NewAccountNo: Code[20];
    begin
        // [SCENARIO] A replay cannot move a redemption to another account.

        // [GIVEN] An order with an existing direct gift payment.
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        NewAccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(100), AccountNo);

        // [WHEN] The same payment is imported with a different redemption account.
        asserterror ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(100), NewAccountNo);

        // [THEN] The import rejects the account change.
        _Assert.ExpectedError('already uses gift card redemption account');
    end;

    [Test]
    procedure SecondGiftCannotUseAnotherRedemptionAccount()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
        NewAccountNo: Code[20];
    begin
        // [SCENARIO] All gift payments on one order must use the same account.

        // [GIVEN] An order with an existing direct gift payment.
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        NewAccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(35), AccountNo);

        // [WHEN] A second gift payment is imported with another redemption account.
        asserterror ImportReceivedPayments(SalesHeader, TwoGiftPaymentsJson(), NewAccountNo);

        // [THEN] The import rejects the account change.
        _Assert.ExpectedError('already uses gift card redemption account');
    end;

    [Test]
    procedure TwoGiftsOnSameAccountCanBeReturned()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        ReturnHeader: Record "Sales Header";
        GLEntry: Record "G/L Entry";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
    begin
        // [SCENARIO] Two gift payments on one account can be returned together.

        // [GIVEN] An invoice paid with two gift cards for 35 and 65.
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(35), AccountNo);
        ImportReceivedPayments(SalesHeader, TwoGiftPaymentsJson(), AccountNo);
        ImportReceivedPayments(SalesHeader, TwoGiftPaymentsJson(), AccountNo);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, AccountNo, 100);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, "Sales Document Type"::"Return Order", true, true, ReturnHeader);

        // [WHEN] A full return is posted against the invoice.
        CreditMemoNo := LibrarySales.PostSalesDocument(ReturnHeader, true, true);

        // [THEN] The redemption account is credited for the combined amount of 100.
        GLEntry.SetRange("Document No.", CreditMemoNo);
        GLEntry.SetRange("G/L Account No.", AccountNo);
        GLEntry.CalcSums(Amount);
        _Assert.AreEqual(-100, GLEntry.Amount, 'Both redemptions must be reversed on their original account.');
        AssertGiftRefundPosted(CreditMemoNo, AccountNo);
    end;

    local procedure TwoGiftPaymentsJson(): Text
    begin
        exit(TwoGiftPaymentsJson(0));
    end;

    local procedure TwoGiftPaymentsJson(CardAmount: Decimal): Text
    var
        SecondGift: Text;
        Card: Text;
    begin
        SecondGift := GiftCardSaleJson(65 - CardAmount).Replace(_GiftCardTxnId, TransactionId(19)).Replace(_GiftCardId, '2381008');
        if CardAmount > 0 then
            Card := ',' + CardSaleJson(CardAmount);
        exit('[' + GiftCardSaleJson(35) + ',' + SecondGift + Card + ']');
    end;

    [Test]
    procedure CardOnlyCreditAfterDeletingFirstGiftPayment()
    begin
        // [SCENARIO] The remaining card covers a credit after removing the first payment.
        // [GIVEN] A credit of 50 copied from an invoice paid with 35 by gift card and 65 by card.
        // [WHEN] The gift payment is deleted and the credit memo is posted.
        // [THEN] The card receives all 50 and no gift refund is posted.

        VerifyCardOnlyCredit(false, true);
    end;

    [Test]
    procedure CardOnlyCreditAfterDeletingLastGiftPayment()
    begin
        // [SCENARIO] The remaining card covers a credit after removing the last payment.
        // [GIVEN] A credit of 50 copied from an invoice paid with 35 by gift card and 65 by card.
        // [WHEN] The gift payment is deleted and the credit memo is posted.
        // [THEN] The card receives all 50 and no gift refund is posted.

        VerifyCardOnlyCredit(true, true);
    end;

    [Test]
    procedure DeletingStandardPaymentKeepsCreditBalance()
    begin
        // [SCENARIO] Deleting an ordinary G/L payment preserves the original balancing account.
        // [GIVEN] A credit memo with an ordinary G/L payment and a card.
        // [WHEN] The G/L payment is deleted.
        // [THEN] The header keeps its original balancing account.

        VerifyCardOnlyCredit(false, false);
    end;

    local procedure VerifyCardOnlyCredit(CardFirst: Boolean; DirectGift: Boolean)
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        GiftAccount: Code[20];
        CardAccount: Code[20];
    begin
        CreateMixedCredit("Sales Document Type"::"Credit Memo", CardFirst, DirectGift, 35, CreditHeader, GiftAccount, CardAccount);
        SetCreditQuantityToOne(CreditHeader);
        FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
        PaymentLine.Delete(true);
        if DirectGift then
            PostCardOnlyRefund(CreditHeader, GiftAccount, CardAccount)
        else begin
            CreditHeader.Get(CreditHeader."Document Type", CreditHeader."No.");
            CreditHeader.TestField("Bal. Account No.", GiftAccount);
        end;
    end;

    [Test]
    procedure CreditAfterZeroGiftPayment()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CardAccount: Code[20];
    begin
        // [SCENARIO] A zero gift amount leaves the credit to the card.

        // [GIVEN] A credit memo for 50 with a gift payment of 35 and a card payment of 65.
        CreatePartialGiftCredit("Sales Document Type"::"Credit Memo", CreditHeader, PaymentLine, CardAccount);

        // [WHEN] The gift amount is set to zero.
        PaymentLine.Validate(Amount, 0);
        PaymentLine.Modify(true);

        // [THEN] Posting refunds the full 50 to the card.
        PostCardOnlyRefund(CreditHeader, PaymentLine."Account No.", CardAccount);
    end;

    [Test]
    procedure CreditAfterSkippingGiftPayment()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CardAccount: Code[20];
    begin
        // [SCENARIO] A skipped gift payment does not consume a credit.

        // [GIVEN] A credit memo for 50 with a gift payment of 35 and a card payment of 65.
        CreatePartialGiftCredit("Sales Document Type"::"Credit Memo", CreditHeader, PaymentLine, CardAccount);

        // [WHEN] The gift payment is skipped.
        PaymentLine.Validate("Skip Posting", true);
        PaymentLine.Modify(true);

        // [THEN] Posting refunds the full 50 to the card.
        PostCardOnlyRefund(CreditHeader, PaymentLine."Account No.", CardAccount);
    end;

    [Test]
    procedure CreditAfterDeletingSkippedGiftPayment()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CardAccount: Code[20];
    begin
        // [SCENARIO] Removing a skipped gift line preserves the card refund.

        // [GIVEN] A credit memo for 50 with a gift payment of 35 and a card payment of 65.
        CreatePartialGiftCredit("Sales Document Type"::"Credit Memo", CreditHeader, PaymentLine, CardAccount);

        // [WHEN] The gift payment is skipped and deleted.
        PaymentLine.Validate("Skip Posting", true);
        PaymentLine.Modify(true);
        PaymentLine.Delete(true);

        // [THEN] Posting refunds the full 50 to the card.
        PostCardOnlyRefund(CreditHeader, PaymentLine."Account No.", CardAccount);
    end;

    [Test]
    procedure CreditAfterDeletingGiftWithoutTrigger()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CardAccount: Code[20];
    begin
        // [SCENARIO] The card refund does not depend on the gift line delete trigger.

        // [GIVEN] A credit memo for 50 with a gift payment of 35 and a card payment of 65.
        CreatePartialGiftCredit("Sales Document Type"::"Credit Memo", CreditHeader, PaymentLine, CardAccount);

        // [WHEN] The gift payment is deleted without running its trigger.
        PaymentLine.Delete(false);

        // [THEN] Posting refunds the full 50 to the card.
        PostCardOnlyRefund(CreditHeader, PaymentLine."Account No.", CardAccount);
    end;

    [Test]
    procedure ReturnAfterDeletingGiftPayment()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CardAccount: Code[20];
    begin
        // [SCENARIO] A return can be refunded after removing the gift payment.

        // [GIVEN] A return order for 50 with a gift payment of 35 and a card payment of 65.
        CreatePartialGiftCredit("Sales Document Type"::"Return Order", CreditHeader, PaymentLine, CardAccount);

        // [WHEN] The gift payment is deleted.
        PaymentLine.Delete(true);

        // [THEN] Posting refunds the full 50 to the card.
        PostCardOnlyRefund(CreditHeader, PaymentLine."Account No.", CardAccount);
    end;

    [Test]
    procedure ReturnAfterSkippingGiftPayment()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CardAccount: Code[20];
    begin
        // [SCENARIO] A return ignores a skipped gift payment.

        // [GIVEN] A return order for 50 with a gift payment of 35 and a card payment of 65.
        CreatePartialGiftCredit("Sales Document Type"::"Return Order", CreditHeader, PaymentLine, CardAccount);

        // [WHEN] The gift payment is skipped.
        PaymentLine.Validate("Skip Posting", true);
        PaymentLine.Modify(true);

        // [THEN] Posting refunds the full 50 to the card.
        PostCardOnlyRefund(CreditHeader, PaymentLine."Account No.", CardAccount);
    end;

    [Test]
    procedure CreditSkipsFirstOfTwoCardAccounts()
    begin
        // [SCENARIO] A credit memo ignores the skipped first card account.
        // [GIVEN] An invoice paid with a gift card and two cards on different accounts.
        // [WHEN] The first card is skipped before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::SkipFirst);
    end;

    [Test]
    procedure CreditSkipsLastOfTwoCardAccounts()
    begin
        // [SCENARIO] A credit memo ignores the skipped last card account.
        // [GIVEN] An invoice paid with a gift card and two cards on different accounts.
        // [WHEN] The last card is skipped before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::SkipLast);
    end;

    [Test]
    procedure ReturnSkipsFirstOfTwoCardAccounts()
    begin
        // [SCENARIO] A return order ignores the skipped first card account.
        // [GIVEN] An invoice paid with a gift card and two cards on different accounts.
        // [WHEN] The first card is skipped before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::SkipFirst);
    end;

    [Test]
    procedure ReturnSkipsLastOfTwoCardAccounts()
    begin
        // [SCENARIO] A return order ignores the skipped last card account.
        // [GIVEN] An invoice paid with a gift card and two cards on different accounts.
        // [WHEN] The last card is skipped before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::SkipLast);
    end;

    [Test]
    procedure CreditSkipsCardAfterGift()
    begin
        // [SCENARIO] A credit memo keeps the gift share when the next card is skipped.
        // [GIVEN] A gift payment of 20 precedes two cards on different accounts.
        // [WHEN] The first card is skipped before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::GiftFirst);
    end;

    [Test]
    procedure CreditSkipsCardBeforeCardOnlyRefund()
    begin
        // [SCENARIO] A credit memo can be covered by the remaining card.
        // [GIVEN] The active card precedes the gift line and can cover 50.
        // [WHEN] The first card is skipped before posting a refund of 50.
        // [THEN] Only the active card is credited for 50.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::GiftLast);
    end;

    [Test]
    procedure CreditDeletesFirstOfTwoCardAccounts()
    begin
        // [SCENARIO] A credit memo ignores the deleted first card account.
        // [GIVEN] An invoice paid with a gift card and two cards on different accounts.
        // [WHEN] The first card is deleted before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::DeleteFirst);
    end;

    [Test]
    procedure ReturnSkipsCardAfterGift()
    begin
        // [SCENARIO] A return order keeps the gift share when the next card is skipped.
        // [GIVEN] A gift payment of 20 precedes two cards on different accounts.
        // [WHEN] The first card is skipped before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::GiftFirst);
    end;

    [Test]
    procedure ReturnSkipsCardBeforeCardOnlyRefund()
    begin
        // [SCENARIO] A return order can be covered by the remaining card.
        // [GIVEN] The active card precedes the gift line and can cover 50.
        // [WHEN] The first card is skipped before posting a refund of 50.
        // [THEN] Only the active card is credited for 50.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::GiftLast);
    end;

    [Test]
    procedure ReturnDeletesFirstOfTwoCardAccounts()
    begin
        // [SCENARIO] A return order ignores the deleted first card account.
        // [GIVEN] An invoice paid with a gift card and two cards on different accounts.
        // [WHEN] The first card is deleted before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::DeleteFirst);
    end;

    [Test]
    procedure CreditDeletesCardOnSecondInvoice()
    begin
        // [SCENARIO] A credit memo uses the card from the second invoice.
        // [GIVEN] The second invoice uses 20 from the gift card and payments from two card accounts.
        // [WHEN] The first card is deleted before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::DeleteOnSecondInvoice);
    end;

    [Test]
    procedure ReturnDeletesCardOnSecondInvoice()
    begin
        // [SCENARIO] A return order uses the card from the second invoice.
        // [GIVEN] The second invoice uses 20 from the gift card and payments from two card accounts.
        // [WHEN] The first card is deleted before posting a refund of 50.
        // [THEN] The gift account receives 20 and the active card receives 30.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::DeleteOnSecondInvoice);
    end;

    [Test]
    procedure CreditRejectsInsufficientActiveCard()
    begin
        // [SCENARIO] Skipping a card cannot shift an uncovered amount to another card.
        // [GIVEN] A credit of 50 with a gift payment of 20, an active card of 10 and a skipped card of 70.
        // [WHEN] The credit memo is posted.
        // [THEN] Posting fails for the missing 20 and all payment lines remain unposted.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::InsufficientCoverage);
    end;

    [Test]
    procedure ReturnRejectsInsufficientActiveCard()
    begin
        // [SCENARIO] A partial return requires enough active payments for the quantity being invoiced.
        // [GIVEN] The return is worth 50 and only a gift payment of 20 and a card payment of 10 remain active.
        // [WHEN] The first return invoice is posted.
        // [THEN] The missing 20 blocks posting and leaves all three payment lines unposted.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::InsufficientCoverage);
    end;

    [Test]
    procedure CreditRejectsSkippedGiftShortfall()
    begin
        // [SCENARIO] A skipped gift cannot increase the amount refunded to the card.
        // [GIVEN] A gift payment of 70 is skipped and the remaining card payment is 30.
        // [WHEN] A credit memo for 50 is posted.
        // [THEN] Posting fails for the uncovered 20 and both payments remain unposted.

        VerifySkippedGiftShortfall("Sales Document Type"::"Credit Memo");
    end;

    [Test]
    procedure ReturnRejectsSkippedGiftShortfall()
    begin
        // [SCENARIO] A skipped gift cannot increase the amount refunded to the card.
        // [GIVEN] A gift payment of 70 is skipped and the remaining card payment is 30.
        // [WHEN] The return order is received and invoiced for 50.
        // [THEN] Posting fails for the uncovered 20 and both payments remain unposted.

        VerifySkippedGiftShortfall("Sales Document Type"::"Return Order");
    end;

    [Test]
    procedure CreditRejectsSkippedGiftAndCardShortfall()
    begin
        // [SCENARIO] A skipped gift and a skipped card cannot cover a partial refund.
        // [GIVEN] Only a card payment of 30 remains active after skipping a gift of 20 and a card of 50.
        // [WHEN] A credit memo for 50 is posted.
        // [THEN] Posting fails for the uncovered 20 and all three payments remain unposted.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::SkipGiftAndCard);
    end;

    [Test]
    procedure ReturnRejectsSkippedGiftAndCardShortfall()
    begin
        // [SCENARIO] A skipped gift and a skipped card cannot cover a partial refund.
        // [GIVEN] Only a card payment of 30 remains active after skipping a gift of 20 and a card of 50.
        // [WHEN] The return order is received and invoiced for 50.
        // [THEN] Posting fails for the uncovered 20 and all three payments remain unposted.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::SkipGiftAndCard);
    end;

    [Test]
    procedure CreditUsesOnlyActiveCardForExactCover()
    begin
        // [SCENARIO] The only active card covers the entire refund.
        // [GIVEN] A gift of 20 and the first card of 30 are skipped, leaving a card payment of 50.
        // [WHEN] A credit memo for 50 is posted.
        // [THEN] Only the active card account is credited for 50.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::SkipGiftAndCard, 50);
    end;

    [Test]
    procedure CreditUsesOnlyActiveCardForPartialRefund()
    begin
        // [SCENARIO] A partial refund uses only the active card.
        // [GIVEN] A gift of 20 and the first card of 20 are skipped, leaving a card payment of 60.
        // [WHEN] A credit memo for 50 is posted.
        // [THEN] Only the active card account is credited for 50.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::SkipGiftAndCard, 60);
    end;

    [Test]
    procedure ReturnUsesOnlyActiveCardForExactCover()
    begin
        // [SCENARIO] The only active card covers the entire refund.
        // [GIVEN] A gift of 20 and the first card of 30 are skipped, leaving a card payment of 50.
        // [WHEN] The return order is received and invoiced for 50.
        // [THEN] Only the active card account is credited for 50.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::SkipGiftAndCard, 50);
    end;

    [Test]
    procedure ReturnUsesOnlyActiveCardForPartialRefund()
    begin
        // [SCENARIO] A partial refund uses only the active card.
        // [GIVEN] A gift of 20 and the first card of 20 are skipped, leaving a card payment of 60.
        // [WHEN] The return order is received and invoiced for 50.
        // [THEN] Only the active card account is credited for 50.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::SkipGiftAndCard, 60);
    end;

    [Test]
    procedure CreditSkipsCardAfterGiftDeletion()
    begin
        // [SCENARIO] A credit memo uses the only remaining card after removal of the gift payment.
        // [GIVEN] An invoice paid by card A (30), a direct gift card (20) and card B (50).
        // [WHEN] The gift is deleted, card A is skipped and the credit memo is posted for 50.
        // [THEN] Only card B receives the payment allocation and the G/L reversal of 50.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::DeleteGiftSkipCard, 50);
    end;

    [Test]
    procedure CreditPartlyRefundsCardAfterGiftDeletion()
    begin
        // [SCENARIO] A credit memo uses the only remaining card after removal of the gift payment.
        // [GIVEN] An invoice paid by card A (20), a direct gift card (20) and card B (60).
        // [WHEN] The gift is deleted, card A is skipped and the credit memo is posted for 50.
        // [THEN] Only card B receives the payment allocation and the G/L reversal of 50.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::DeleteGiftSkipCard, 60);
    end;

    [Test]
    procedure CreditDeletesGiftAndFirstCard()
    begin
        // [SCENARIO] A credit memo uses the only remaining card after removal of the gift payment.
        // [GIVEN] An invoice paid by card A (30), a direct gift card (20) and card B (50).
        // [WHEN] The gift is deleted, card A is deleted and the credit memo is posted for 50.
        // [THEN] Only card B receives the payment allocation and the G/L reversal of 50.

        VerifyTwoCardRefund("Sales Document Type"::"Credit Memo", _CardRefundScenario::DeleteGiftAndCard, 50);
    end;

    [Test]
    procedure CreditRejectsSkippedOnlyCardBeforeGift()
    begin
        // [SCENARIO] Deleting the gift must not let a skipped card cover a credit memo.
        // [GIVEN] An invoice paid with a card of 65 followed by a gift of 35.
        // [WHEN] The gift is deleted and the only card is skipped on the credit memo for 65.
        // [THEN] Posting fails without consuming the card and succeeds once the card is enabled.

        VerifyOnlyCardSkippedAfterGiftDeletion("Sales Document Type"::"Credit Memo", true);
    end;

    [Test]
    procedure CreditRejectsSkippedOnlyCardAfterGift()
    begin
        // [SCENARIO] Deleting the gift must not let a skipped card cover a credit memo.
        // [GIVEN] An invoice paid with a gift of 35 followed by a card of 65.
        // [WHEN] The gift is deleted and the only card is skipped on the credit memo for 65.
        // [THEN] Posting fails without consuming the card and succeeds once the card is enabled.

        VerifyOnlyCardSkippedAfterGiftDeletion("Sales Document Type"::"Credit Memo", false);
    end;

    [Test]
    procedure ReturnSkipsCardAfterGiftDeletion()
    begin
        // [SCENARIO] A return order uses the only remaining card after removal of the gift payment.
        // [GIVEN] An invoice paid by card A (30), a direct gift card (20) and card B (50).
        // [WHEN] The gift is deleted, card A is skipped and the return order is posted for 50.
        // [THEN] Only card B receives the payment allocation and the G/L reversal of 50.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::DeleteGiftSkipCard, 50);
    end;

    [Test]
    procedure ReturnPartlyRefundsCardAfterGiftDeletion()
    begin
        // [SCENARIO] A return order uses the only remaining card after removal of the gift payment.
        // [GIVEN] An invoice paid by card A (20), a direct gift card (20) and card B (60).
        // [WHEN] The gift is deleted, card A is skipped and the return order is posted for 50.
        // [THEN] Only card B receives the payment allocation and the G/L reversal of 50.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::DeleteGiftSkipCard, 60);
    end;

    [Test]
    procedure ReturnDeletesGiftAndFirstCard()
    begin
        // [SCENARIO] A return order uses the only remaining card after removal of the gift payment.
        // [GIVEN] An invoice paid by card A (30), a direct gift card (20) and card B (50).
        // [WHEN] The gift is deleted, card A is deleted and the return order is posted for 50.
        // [THEN] Only card B receives the payment allocation and the G/L reversal of 50.

        VerifyTwoCardRefund("Sales Document Type"::"Return Order", _CardRefundScenario::DeleteGiftAndCard, 50);
    end;

    [Test]
    procedure ReturnRejectsSkippedOnlyCardBeforeGift()
    begin
        // [SCENARIO] Deleting the gift must not let a skipped card cover a return order.
        // [GIVEN] An invoice paid with a card of 65 followed by a gift of 35.
        // [WHEN] The gift is deleted and the only card is skipped on the return order for 65.
        // [THEN] Posting fails without consuming the card and succeeds once the card is enabled.

        VerifyOnlyCardSkippedAfterGiftDeletion("Sales Document Type"::"Return Order", true);
    end;

    [Test]
    procedure ReturnRejectsSkippedOnlyCardAfterGift()
    begin
        // [SCENARIO] Deleting the gift must not let a skipped card cover a return order.
        // [GIVEN] An invoice paid with a gift of 35 followed by a card of 65.
        // [WHEN] The gift is deleted and the only card is skipped on the return order for 65.
        // [THEN] Posting fails without consuming the card and succeeds once the card is enabled.

        VerifyOnlyCardSkippedAfterGiftDeletion("Sales Document Type"::"Return Order", false);
    end;

    [Test]
    procedure SecondCreditUsesSecondCardAndGift()
    begin
        // [SCENARIO] A second credit memo must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next credit memo, the gift payment is kept and 70 is refunded.
        // [THEN] The gift account receives 20 and only card B receives the remaining 50.

        VerifySecondCardRefund("Sales Document Type"::"Credit Memo", _SecondCardRefundScenario::KeepGift);
    end;

    [Test]
    procedure SecondCreditUsesSecondCardAfterDeletingGift()
    begin
        // [SCENARIO] A second credit memo must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next credit memo, the gift payment is deleted and 50 is refunded.
        // [THEN] Only card B receives the allocation and G/L reversal of 50.

        VerifySecondCardRefund("Sales Document Type"::"Credit Memo", _SecondCardRefundScenario::DeleteGift);
    end;

    [Test]
    procedure SecondCreditUsesSecondCardAfterSkippingGift()
    begin
        // [SCENARIO] A second credit memo must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next credit memo, the gift payment is marked Skip Posting and 50 is refunded.
        // [THEN] Only card B receives the allocation and G/L reversal of 50.

        VerifySecondCardRefund("Sales Document Type"::"Credit Memo", _SecondCardRefundScenario::SkipGift);
    end;

    [Test]
    procedure SecondCreditUsesSecondCardWithFirstCardAtZero()
    begin
        // [SCENARIO] A second credit memo must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next credit memo, the gift payment is deleted and card A is set to zero and 50 is refunded.
        // [THEN] Only card B receives the allocation and G/L reversal of 50.

        VerifySecondCardRefund("Sales Document Type"::"Credit Memo", _SecondCardRefundScenario::ZeroFirstCard);
    end;

    [Test]
    procedure SecondReturnUsesSecondCardAndGift()
    begin
        // [SCENARIO] A second return order must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next return order, the gift payment is kept and 70 is refunded.
        // [THEN] The gift account receives 20 and only card B receives the remaining 50.

        VerifySecondCardRefund("Sales Document Type"::"Return Order", _SecondCardRefundScenario::KeepGift);
    end;

    [Test]
    procedure SecondReturnUsesSecondCardAfterDeletingGift()
    begin
        // [SCENARIO] A second return order must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next return order, the gift payment is deleted and 50 is refunded.
        // [THEN] Only card B receives the allocation and G/L reversal of 50.

        VerifySecondCardRefund("Sales Document Type"::"Return Order", _SecondCardRefundScenario::DeleteGift);
    end;

    [Test]
    procedure SecondReturnUsesSecondCardAfterSkippingGift()
    begin
        // [SCENARIO] A second return order must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next return order, the gift payment is marked Skip Posting and 50 is refunded.
        // [THEN] Only card B receives the allocation and G/L reversal of 50.

        VerifySecondCardRefund("Sales Document Type"::"Return Order", _SecondCardRefundScenario::SkipGift);
    end;

    [Test]
    procedure SecondReturnUsesSecondCardWithFirstCardAtZero()
    begin
        // [SCENARIO] A second return order must not credit an already refunded card.
        // [GIVEN] An invoice paid by card A (30), a gift card (20) and card B (50), with A fully refunded.
        // [WHEN] On the next return order, the gift payment is deleted and card A is set to zero and 50 is refunded.
        // [THEN] Only card B receives the allocation and G/L reversal of 50.

        VerifySecondCardRefund("Sales Document Type"::"Return Order", _SecondCardRefundScenario::ZeroFirstCard);
    end;

    local procedure VerifySecondCardRefund(DocumentType: Enum "Sales Document Type"; Scenario: Option)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentMethod: Record "Payment Method";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        FirstCardAccount: Code[20];
        SecondCardAccount: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
        GiftAmount: Decimal;
        SecondGatewayTok: Label 'second_card', Locked = true;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        PaymentMethod.Get('SPFYPMT');
        FirstCardAccount := PaymentMethod."Bal. Account No.";
        SecondCardAccount := EnsureCardMapping('SPFYPMT2', SecondGatewayTok);
        ImportReceivedPayments(SalesHeader, '[' + CardSaleJson(30, TransactionId(1), _GatewayLbl) + ',' + GiftCardSaleJson(20) + ',' +
            CardSaleJson(50, TransactionId(9), SecondGatewayTok) + ']', GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, FirstCardAccount, 30);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 20);
        AssertPaymentDebit(InvoiceNo, SecondCardAccount, 50);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        SetCreditAmount(CreditHeader, 30);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundAmount(CreditMemoNo, FirstCardAccount, 30);
        AssertRefundAmount(CreditMemoNo, GiftAccount, 0);
        AssertRefundAmount(CreditMemoNo, SecondCardAccount, 0);

        Clear(CreditHeader);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        CreditHeader.TestField("Bal. Account No.", FirstCardAccount);
        FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
        case Scenario of
            _SecondCardRefundScenario::KeepGift:
                GiftAmount := 20;
            _SecondCardRefundScenario::SkipGift:
                begin
                    PaymentLine.Validate("Skip Posting", true);
                    PaymentLine.Modify(true);
                end;
            _SecondCardRefundScenario::DeleteGift, _SecondCardRefundScenario::ZeroFirstCard:
                PaymentLine.Delete(true);
        end;
        if Scenario = _SecondCardRefundScenario::ZeroFirstCard then begin
            PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
            PaymentLine.SetRange("Account No.", FirstCardAccount);
            PaymentLine.FindFirst();
            PaymentLine.Validate(Amount, 0);
            PaymentLine.Modify(true);
        end;

        CreditHeader.Get(DocumentType, CreditHeader."No.");
        SetCreditAmount(CreditHeader, 50 + GiftAmount);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document Type", 0);
        PaymentLine.SetRange("Document No.", CreditMemoNo);
        PaymentLine.SetRange("Account No.", FirstCardAccount);
        _Assert.IsTrue(PaymentLine.IsEmpty(), 'The first card has already been refunded.');
        PaymentLine.SetRange("Account No.", SecondCardAccount);
        PaymentLine.FindFirst();
        PaymentLine.TestField(Amount, 50);
        AssertRefundAmount(CreditMemoNo, FirstCardAccount, 0);
        AssertRefundSplit(CreditMemoNo, GiftAccount, SecondCardAccount, GiftAmount, 50 + GiftAmount);
    end;

    local procedure VerifyOnlyCardSkippedAfterGiftDeletion(DocumentType: Enum "Sales Document Type"; CardFirst: Boolean)
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateMixedCredit(DocumentType, CardFirst, true, 35, CreditHeader, GiftAccount, CardAccount);
        SetCreditAmount(CreditHeader, 65);
        FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
        PaymentLine.Delete(true);
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        PaymentLine.FindFirst();
        PaymentLine.TestField("Account No.", CardAccount);
        PaymentLine.Validate("Skip Posting", true);
        PaymentLine.Modify(true);
        CreditHeader.Get(DocumentType, CreditHeader."No.");

        asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);
        _Assert.ExpectedError('No active refund payment covers the remaining amount of 65');
        PaymentLine.Find();
        PaymentLine.TestField(Posted, false);
        PaymentLine.TestField(Amount, 65);
        PaymentLine.Validate("Skip Posting", false);
        PaymentLine.Modify(true);
        CreditHeader.Get(DocumentType, CreditHeader."No.");
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundAmount(CreditMemoNo, CardAccount, 65);
        AssertRefundAmount(CreditMemoNo, GiftAccount, 0);
    end;

    local procedure VerifySkippedGiftShortfall(DocumentType: Enum "Sales Document Type")
    var
        CreditHeader: Record "Sales Header";
        GiftAccount: Code[20];
        CardAccount: Code[20];
    begin
        CreateMixedCredit(DocumentType, false, true, 70, CreditHeader, GiftAccount, CardAccount);
        SetCreditQuantityToOne(CreditHeader);
        SkipGiftAndAssertShortfall(CreditHeader, GiftAccount, 2);
    end;

    local procedure SkipGiftAndAssertShortfall(CreditHeader: Record "Sales Header"; GiftAccount: Code[20]; PaymentCount: Integer)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
    begin
        FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
        PaymentLine.Validate("Skip Posting", true);
        PaymentLine.Modify(true);

        asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);
        _Assert.ExpectedError('No active refund payment covers the remaining amount of 20');
        PaymentLine.SetRange("Source Table No.");
        PaymentLine.SetRange(Posted, false);
        _Assert.AreEqual(PaymentCount, PaymentLine.Count(), 'All payments must remain unposted.');
    end;

    local procedure VerifyTwoCardRefund(DocumentType: Enum "Sales Document Type"; Scenario: Option)
    begin
        VerifyTwoCardRefund(DocumentType, Scenario, 30);
    end;

    local procedure VerifyTwoCardRefund(DocumentType: Enum "Sales Document Type"; Scenario: Option; ActiveAmount: Decimal)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentMethod: Record "Payment Method";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        ExcludedAccount: Code[20];
        ActiveAccount: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
        ExcludedTxnId: Text[30];
        ActiveTxnId: Text[30];
        GiftAmount: Decimal;
        ExpectedGiftAmount: Decimal;
        Transactions: Text;
        SecondGatewayTok: Label 'second_card', Locked = true;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        PaymentMethod.Get('SPFYPMT');
        ExcludedAccount := PaymentMethod."Bal. Account No.";
        ActiveAccount := EnsureCardMapping('SPFYPMT2', SecondGatewayTok);
        ExcludedTxnId := TransactionId(1);
        ActiveTxnId := TransactionId(9);
        GiftAmount := 20;
        ExpectedGiftAmount := 20;
        case Scenario of
            _CardRefundScenario::InsufficientCoverage:
                ActiveAmount := 10;
            _CardRefundScenario::SkipLast:
                begin
                    ExcludedTxnId := TransactionId(9);
                    ActiveTxnId := TransactionId(1);
                end;
            _CardRefundScenario::GiftFirst:
                ExcludedTxnId := TransactionId(5);
            _CardRefundScenario::DeleteOnSecondInvoice:
                begin
                    SalesLine.Validate(Quantity, 3);
                    SalesLine.Validate("Unit Price", 50);
                    SalesLine.Modify(true);
                    GiftAmount := 70;
                    ExcludedTxnId := TransactionId(5);
                end;
            _CardRefundScenario::GiftLast:
                begin
                    _GiftCardTxnId := TransactionId(12);
                    ActiveAmount := 50;
                    ExpectedGiftAmount := 0;
                end;
        end;
        Transactions := '[' + CardSaleJson(80 - ActiveAmount, ExcludedTxnId, _GatewayLbl) + ',' + GiftCardSaleJson(GiftAmount) + ',' + CardSaleJson(ActiveAmount, ActiveTxnId, SecondGatewayTok) + ']';
        ImportReceivedPayments(SalesHeader, Transactions, GiftAccount);
        if Scenario = _CardRefundScenario::DeleteOnSecondInvoice then
            PostFirstPaymentInvoice(SalesHeader, SalesLine, GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, ExcludedAccount, 80 - ActiveAmount);
        AssertPaymentDebit(InvoiceNo, ActiveAccount, ActiveAmount);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 20);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        SetCreditQuantityToOne(CreditHeader);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", DocumentType);
        PaymentLine.SetRange("Document No.", CreditHeader."No.");
        if Scenario = _CardRefundScenario::SkipLast then
            CreditHeader.TestField("Bal. Account No.", ActiveAccount)
        else
            CreditHeader.TestField("Bal. Account No.", ExcludedAccount);
        if Scenario in [_CardRefundScenario::DeleteGiftSkipCard, _CardRefundScenario::DeleteGiftAndCard] then begin
            FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
            PaymentLine.Delete(true);
            PaymentLine.SetRange("Source Table No.");
            ExpectedGiftAmount := 0;
        end;
        PaymentLine.SetRange("Account No.", ExcludedAccount);
        PaymentLine.FindFirst();
        if Scenario in [_CardRefundScenario::DeleteFirst, _CardRefundScenario::DeleteOnSecondInvoice, _CardRefundScenario::DeleteGiftAndCard] then
            PaymentLine.Delete(true)
        else begin
            PaymentLine.Validate("Skip Posting", true);
            PaymentLine.Modify(true);
        end;
        if Scenario = _CardRefundScenario::SkipGiftAndCard then begin
            if ActiveAmount < 50 then begin
                SkipGiftAndAssertShortfall(CreditHeader, GiftAccount, 3);
                exit;
            end;
            FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
            PaymentLine.Validate("Skip Posting", true);
            PaymentLine.Modify(true);
            ExpectedGiftAmount := 0;
        end;
        if Scenario = _CardRefundScenario::InsufficientCoverage then begin
            asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);
            _Assert.ExpectedError('No active refund payment covers the remaining amount of 20');
            PaymentLine.SetRange("Account No.");
            PaymentLine.SetRange(Posted, false);
            _Assert.AreEqual(3, PaymentLine.Count(), 'All three payments must remain unposted.');
            exit;
        end;
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);

        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document No.", CreditMemoNo);
        if ExpectedGiftAmount = 0 then
            _Assert.AreEqual(1, PaymentLine.Count(), 'Only the active card should be refunded.')
        else
            _Assert.AreEqual(2, PaymentLine.Count(), 'Only the active card and gift payment should be refunded.');
        PaymentLine.SetRange("Account No.", ActiveAccount);
        PaymentLine.FindFirst();
        PaymentLine.TestField(Amount, 50 - ExpectedGiftAmount);
        AssertRefundSplit(CreditMemoNo, GiftAccount, ActiveAccount, ExpectedGiftAmount);
        AssertNoCardRefund(CreditMemoNo, ExcludedAccount);
    end;

    local procedure PostFirstPaymentInvoice(var SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line"; AccountNo: Code[20])
    var
        LibrarySales: Codeunit "Library - Sales";
        InvoiceNo: Code[20];
    begin
        SalesLine.Validate("Qty. to Ship", 1);
        SalesLine.Validate("Qty. to Invoice", 1);
        SalesLine.Modify(true);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, AccountNo, 50);

        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        SalesLine.Find();
        SalesLine.Validate("Qty. to Ship", 2);
        SalesLine.Validate("Qty. to Invoice", 2);
        SalesLine.Modify(true);
    end;

    local procedure AssertNoCardRefund(CreditMemoNo: Code[20]; AccountNo: Code[20])
    var
        GLEntry: Record "G/L Entry";
    begin
        GLEntry.SetRange("Document No.", CreditMemoNo);
        GLEntry.SetRange("G/L Account No.", AccountNo);
        _Assert.IsTrue(GLEntry.IsEmpty(), 'No G/L entry should be posted to the skipped card account.');
    end;

    [Test]
    procedure GiftOnlyCreditAfterRemovingCard()
    begin
        // [SCENARIO] A credit can be paid entirely by gift card after removing the card.
        // [GIVEN] The card line precedes a direct gift payment of 50.
        // [WHEN] The card is deleted and a refund of 50 is posted.
        // [THEN] Only the gift account is credited for 50.

        VerifyCardFirstRefund("Sales Document Type"::"Credit Memo", false, true);
    end;

    [Test]
    procedure GiftOnlyReturnAfterRemovingCard()
    begin
        // [SCENARIO] A return can be paid entirely by gift card after removing the card.
        // [GIVEN] The card line precedes a direct gift payment of 50.
        // [WHEN] The card is deleted and a refund of 50 is posted.
        // [THEN] Only the gift account is credited for 50.

        VerifyCardFirstRefund("Sales Document Type"::"Return Order", false, true);
    end;

    [Test]
    procedure GiftOnlyCreditAfterSkippingCard()
    begin
        // [SCENARIO] A credit can be paid entirely by gift card after skipping the card.
        // [GIVEN] The card line precedes a direct gift payment of 50.
        // [WHEN] The card is skipped and a refund of 50 is posted.
        // [THEN] Only the gift account is credited for 50.

        VerifyCardFirstRefund("Sales Document Type"::"Credit Memo", true, true);
    end;

    [Test]
    procedure GiftOnlyReturnAfterSkippingCard()
    begin
        // [SCENARIO] A return can be paid entirely by gift card after skipping the card.
        // [GIVEN] The card line precedes a direct gift payment of 50.
        // [WHEN] The card is skipped and a refund of 50 is posted.
        // [THEN] Only the gift account is credited for 50.

        VerifyCardFirstRefund("Sales Document Type"::"Return Order", true, true);
    end;

    [Test]
    procedure SkippedCardWithoutDirectGiftKeepsStandardRefund()
    begin
        // [SCENARIO] A standard credit retains the existing card allocation.
        // [GIVEN] A regular G/L payment follows a card payment.
        // [WHEN] The card is skipped and a refund of 50 is posted.
        // [THEN] The card account is credited for 50.

        VerifyCardFirstRefund("Sales Document Type"::"Credit Memo", true, false);
    end;

    local procedure VerifyCardFirstRefund(DocumentType: Enum "Sales Document Type"; SkipCard: Boolean; DirectGift: Boolean)
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateMixedCredit(DocumentType, true, DirectGift, 50, CreditHeader, GiftAccount, CardAccount);
        SetCreditQuantityToOne(CreditHeader);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", DocumentType);
        PaymentLine.SetRange("Document No.", CreditHeader."No.");
        PaymentLine.FindFirst();
        PaymentLine.TestField("Account No.", CardAccount);
        if SkipCard then begin
            PaymentLine.Validate("Skip Posting", true);
            PaymentLine.Modify(true);
        end else
            PaymentLine.Delete(true);

        CreditHeader.Get(DocumentType, CreditHeader."No.");
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        if DirectGift then
            AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, 50)
        else
            AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, 0);

        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document No.", CreditMemoNo);
        _Assert.AreEqual(1, PaymentLine.Count(), 'Only the payment covering the refund should be copied.');
        PaymentLine.FindFirst();
        PaymentLine.TestField(Amount, 50);
        if DirectGift then
            PaymentLine.TestField("Account No.", GiftAccount)
        else
            PaymentLine.TestField("Account No.", CardAccount);
    end;

    local procedure CreatePartialGiftCredit(DocumentType: Enum "Sales Document Type"; var CreditHeader: Record "Sales Header"; var PaymentLine: Record "NPR Magento Payment Line"; var CardAccount: Code[20])
    var
        GiftAccount: Code[20];
    begin
        CreateMixedCredit(DocumentType, false, true, 35, CreditHeader, GiftAccount, CardAccount);
        SetCreditQuantityToOne(CreditHeader);
        FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
    end;

    local procedure SetCreditQuantityToOne(CreditHeader: Record "Sales Header")
    var
        CreditLine: Record "Sales Line";
    begin
        CreditLine.SetRange("Document Type", CreditHeader."Document Type");
        CreditLine.SetRange("Document No.", CreditHeader."No.");
        CreditLine.FindFirst();
        CreditLine.Validate(Quantity, 1);
        CreditLine.Modify(true);
    end;

    local procedure PostCardOnlyRefund(CreditHeader: Record "Sales Header"; GiftAccount: Code[20]; CardAccount: Code[20])
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        CreditMemoNo: Code[20];
    begin
        CreditHeader.Get(CreditHeader."Document Type", CreditHeader."No.");
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, 0);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document No.", CreditMemoNo);
        _Assert.AreEqual(1, PaymentLine.Count(), 'Only the card payment should be copied to the posted credit memo.');
        PaymentLine.FindFirst();
        PaymentLine.TestField("Account No.", CardAccount);
        PaymentLine.TestField(Amount, 50);
    end;

    [Test]
    procedure DirectImportReservesLinkedVoucherSale()
    begin
        // [SCENARIO] A linked gift sale keeps its retail voucher reservation.

        // [GIVEN] A Shopify gift card linked to a retail voucher.
        Initialize();

        // [WHEN] The sale of 100 is imported repeatedly.
        // [THEN] One voucher payment reserves 100.

        VerifyLinkedVoucherImport('SPFYPA-NPSALE', GiftCardOnlyJson(100));
    end;

    [Test]
    procedure DirectImportReservesLinkedVoucherCapture()
    begin
        // [SCENARIO] A linked gift capture keeps its retail voucher reservation.

        // [GIVEN] A Shopify gift card linked to a retail voucher.
        Initialize();

        // [WHEN] The capture of 100 is imported repeatedly.
        // [THEN] One voucher payment reserves 100.

        VerifyLinkedVoucherImport('SPFYPA-NPCAPTURE', '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 0) + ',' + GiftCaptureJson(100) + ']');
    end;

    [Test]
    procedure DirectImportSeparatesVoucherAndNativeGift()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
    begin
        // [SCENARIO] Linked and native gift cards keep separate payment types.

        // [GIVEN] An order paid with one linked gift card and one native gift card.
        Initialize();
        InsertOrder('SPFYPA-NPMIXED', 100);
        SalesHeader.Get(SalesHeader."Document Type"::Order, 'SPFYPA-NPMIXED');
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();

        // [WHEN] Both transactions are imported twice.
        ImportReceivedPayments(SalesHeader, TwoGiftPaymentsJson(), AccountNo);
        ImportReceivedPayments(SalesHeader, TwoGiftPaymentsJson(), AccountNo);

        // [THEN] Only 35 is reserved on the voucher and 65 goes to the redemption account.
        FindGiftPayment(SalesHeader, AccountNo, PaymentLine);
        PaymentLine.TestField(Amount, 65);
        _Assert.AreEqual(35, OrderVoucherReservation(SalesHeader."No."), 'Only the linked card must reserve a voucher.');
    end;

    local procedure VerifyLinkedVoucherImport(OrderNo: Code[20]; Transactions: Text)
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        Reservation: Record "NPR NpRv Sales Line";
        LibraryERM: Codeunit "Library - ERM";
        AccountNo: Code[20];
    begin
        InsertOrder(OrderNo, 100);
        SalesHeader.Get(SalesHeader."Document Type"::Order, OrderNo);
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        ImportReceivedPayments(SalesHeader, Transactions, '');

        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", OrderNo);
        _Assert.AreEqual(1, PaymentLine.Count(), 'Reimport must keep a single voucher payment.');
        PaymentLine.FindFirst();
        PaymentLine.TestField("Payment Type", PaymentLine."Payment Type"::Voucher);
        PaymentLine.TestField("Source Table No.", Database::"NPR NpRv Voucher");
        PaymentLine.TestField("Source No.", 'SPFYPMTGC01');
        PaymentLine.TestField(Amount, 100);
        Reservation.SetRange("Reservation Line Id", PaymentLine.SystemId);
        _Assert.AreEqual(1, Reservation.Count(), 'The linked voucher must be reserved once.');
        Reservation.FindFirst();
        Reservation.TestField("Voucher No.", PaymentLine."Source No.");
        Reservation.TestField(Amount, 100);
    end;

    [Test]
    procedure DirectGiftPaymentCanBeInvoicedInParts()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A second invoice posts only the remaining redemption.

        // [GIVEN] A gift card paid for two items of 50 and the first item has been invoiced.
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(100), AccountNo);
        SalesLine.Validate("Qty. to Ship", 1);
        SalesLine.Validate("Qty. to Invoice", 1);
        SalesLine.Modify(true);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, AccountNo, 50);

        // [WHEN] The second item is shipped and invoiced.
        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        SalesLine.Find();
        SalesLine.Validate("Qty. to Ship", 1);
        SalesLine.Validate("Qty. to Invoice", 1);
        SalesLine.Modify(true);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] The second invoice debits the remaining 50 to the redemption account.
        AssertPaymentDebit(InvoiceNo, AccountNo, 50);
    end;

    [Test]
    procedure DirectGiftAndCardPaymentsSettleInvoice()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentMethod: Record "Payment Method";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] Mixed payments settle the full invoice.

        // [GIVEN] A gift payment of 35 and a card payment of 65.
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        ImportReceivedPayments(SalesHeader, '[' + GiftCardSaleJson(35) + ',' + CardSaleJson(65) + ']', AccountNo);

        // [WHEN] The order is shipped and invoiced.
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] Both accounts receive their respective shares and the ledger entry closes.
        AssertPaymentDebit(InvoiceNo, AccountNo, 35);
        PaymentMethod.Get('SPFYPMT');
        AssertPaymentDebit(InvoiceNo, PaymentMethod."Bal. Account No.", 65);
        CustLedgerEntry.SetRange("Customer No.", SalesLine."Sell-to Customer No.");
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Invoice);
        CustLedgerEntry.SetRange("Document No.", InvoiceNo);
        CustLedgerEntry.FindFirst();
        _Assert.IsFalse(CustLedgerEntry.Open, 'Both payments must settle the invoice.');
    end;

    [Test]
    procedure DirectGiftPaymentCanBeReversedOnCreditMemo()
    begin
        // [SCENARIO] An unbalanced credit reverses a gift redemption.
        // [GIVEN] An invoice paid with a native gift card for 100.
        // [WHEN] A credit memo is posted without a balancing account.
        // [THEN] The redemption account is credited once for 100 and the entry closes.

        VerifyGiftCreditMemo(false, true);
    end;

    [Test]
    procedure BalancedCreditMemoDoesNotReverseGiftPaymentTwice()
    begin
        // [SCENARIO] Sales posting can settle a gift credit exactly once.
        // [GIVEN] An invoice paid with a native gift card for 100.
        // [WHEN] A credit memo is posted with a balancing account.
        // [THEN] The redemption account is credited once for 100 and the entry closes.

        VerifyGiftCreditMemo(true, true);
    end;

    [Test]
    procedure CreditMemoLeavesUnrelatedGLPaymentAlone()
    begin
        // [SCENARIO] An unrelated G/L payment does not trigger a gift reversal.
        // [GIVEN] An invoice settled with an ordinary G/L payment.
        // [WHEN] A credit memo is posted without a balancing account.
        // [THEN] The gift refund logic leaves the account untouched.

        VerifyGiftCreditMemo(false, false);
    end;

    local procedure VerifyGiftCreditMemo(Balanced: Boolean; DirectGift: Boolean)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        GLEntry: Record "G/L Entry";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(100), AccountNo);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, AccountNo, 100);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, "Sales Document Type"::"Credit Memo", Balanced, DirectGift, CreditHeader);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        GLEntry.SetRange("Document No.", CreditMemoNo);
        GLEntry.SetRange("G/L Account No.", AccountNo);
        GLEntry.CalcSums(Amount);
        if not DirectGift then begin
            _Assert.AreEqual(0, GLEntry.Amount, 'An unrelated G/L payment must not be refunded as a gift card.');
            exit;
        end;
        _Assert.AreEqual(-100, GLEntry.Amount, 'The credit memo must reverse the gift redemption once.');
        AssertGiftRefundPosted(CreditMemoNo, AccountNo);
    end;

    [Test]
    procedure MixedCreditMemoWithGiftPaymentFirst()
    begin
        // [SCENARIO] A credit memo separates payments when the gift line comes first.
        // [GIVEN] A posted invoice paid with a gift card for 35 and a card for 65.
        // [WHEN] The full credit memo is posted.
        // [THEN] The redemption account is credited for 35 and the card account for 65.

        VerifyMixedCredit("Sales Document Type"::"Credit Memo", false, true);
    end;

    [Test]
    procedure MixedCreditMemoWithCardPaymentFirst()
    begin
        // [SCENARIO] A credit memo separates payments when the card line comes first.
        // [GIVEN] A posted invoice paid with a gift card for 35 and a card for 65.
        // [WHEN] The full credit memo is posted.
        // [THEN] The redemption account is credited for 35 and the card account for 65.

        VerifyMixedCredit("Sales Document Type"::"Credit Memo", true, true);
    end;

    [Test]
    procedure MixedCreditMemoWithoutDirectGiftKeepsBalancingAccount()
    begin
        // [SCENARIO] A standard credit memo retains its balancing account.
        // [GIVEN] An ordinary G/L payment and a card payment.
        // [WHEN] The full credit memo is posted.
        // [THEN] The original balancing account receives all 100.

        VerifyMixedCredit("Sales Document Type"::"Credit Memo", false, false);
    end;

    [Test]
    procedure MixedReturnOrderWithGiftPaymentFirst()
    begin
        // [SCENARIO] A return order separates payments when the gift line comes first.
        // [GIVEN] A posted invoice paid with a gift card for 35 and a card for 65.
        // [WHEN] The full return order is posted.
        // [THEN] The redemption account is credited for 35 and the card account for 65.

        VerifyMixedCredit("Sales Document Type"::"Return Order", false, true);
    end;

    [Test]
    procedure MixedReturnOrderWithCardPaymentFirst()
    begin
        // [SCENARIO] A return order separates payments when the card line comes first.
        // [GIVEN] A posted invoice paid with a gift card for 35 and a card for 65.
        // [WHEN] The full return order is posted.
        // [THEN] The redemption account is credited for 35 and the card account for 65.

        VerifyMixedCredit("Sales Document Type"::"Return Order", true, true);
    end;

    [Test]
    procedure ReturnOrderWithoutDirectGiftKeepsBalancingAccount()
    begin
        // [SCENARIO] A standard return order retains its balancing account.
        // [GIVEN] An ordinary G/L payment and a card payment.
        // [WHEN] The full return order is posted.
        // [THEN] The original balancing account receives all 100.

        VerifyMixedCredit("Sales Document Type"::"Return Order", false, false);
    end;

    [Test]
    procedure PartialReturnExhaustsGiftBeforeCard()
    begin
        // [SCENARIO] The first partial return uses the entire gift card balance.
        // [GIVEN] A gift card payment of 35 followed by a card payment of 65.
        // [WHEN] The return is invoiced in two parts of 50.
        // [THEN] The first credit refunds 35 to the gift card and 15 to the card, leaving 50 on the card.

        VerifyPartialReturn(false, 35, 35);
    end;

    [Test]
    procedure PartialReturnSeparatesGiftThenCard()
    begin
        // [SCENARIO] The gift card alone covers the first partial return.
        // [GIVEN] A gift card payment of 50 followed by a card payment of 50.
        // [WHEN] The return is invoiced in two parts of 50.
        // [THEN] The first credit refunds only the gift card and the second only the ordinary card.

        VerifyPartialReturn(false, 50, 50);
    end;

    [Test]
    procedure PartialReturnSeparatesCardThenGift()
    begin
        // [SCENARIO] The ordinary card alone covers the first partial return.
        // [GIVEN] A card payment of 50 followed by a gift card payment of 50.
        // [WHEN] The return is invoiced in two parts of 50.
        // [THEN] The first credit refunds only the ordinary card and the second only the gift card.

        VerifyPartialReturn(true, 50, 0);
    end;

    [Test]
    procedure PartialReturnExhaustsCardBeforeGift()
    begin
        // [SCENARIO] The first partial return uses the entire card payment.
        // [GIVEN] A card payment of 35 followed by a gift card payment of 65.
        // [WHEN] The return is invoiced in two parts of 50.
        // [THEN] The first credit refunds 35 to the card and 15 to the gift card, leaving 50 on the gift card.

        VerifyPartialReturn(true, 65, 15);
    end;

    local procedure VerifyPartialReturn(CardFirst: Boolean; GiftAmount: Decimal; FirstGiftAmount: Decimal)
    var
        ReturnHeader: Record "Sales Header";
        ReturnLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateMixedCredit("Sales Document Type"::"Return Order", CardFirst, true, GiftAmount, ReturnHeader, GiftAccount, CardAccount);
        ReturnLine.SetRange("Document Type", ReturnHeader."Document Type");
        ReturnLine.SetRange("Document No.", ReturnHeader."No.");
        ReturnLine.FindFirst();
        ReturnLine.Validate("Return Qty. to Receive", 1);
        ReturnLine.Validate("Qty. to Invoice", 1);
        ReturnLine.Modify(true);
        CreditMemoNo := LibrarySales.PostSalesDocument(ReturnHeader, true, true);
        AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, FirstGiftAmount);

        ReturnHeader.Get(ReturnHeader."Document Type", ReturnHeader."No.");
        CreditMemoNo := LibrarySales.PostSalesDocument(ReturnHeader, true, true);
        AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, GiftAmount - FirstGiftAmount);
    end;

    [Test]
    procedure SeparateCreditsRespectRedeemedGiftAmount()
    begin
        // [SCENARIO] Separate credits cannot reverse the same gift twice.
        // [GIVEN] A gift payment of 30 and a card payment of 70.
        // [WHEN] Two credits of 50 are copied separately from the same invoice.
        // [THEN] The first credit refunds the full gift payment of 30 and the second refunds only the card.

        VerifySeparateCredits(30, false);
    end;

    [Test]
    procedure SecondCreditUsesOnlyRemainingGiftAmount()
    begin
        // [SCENARIO] A second credit can use the unrefunded gift balance.
        // [GIVEN] A gift payment of 70 and a card payment of 30.
        // [WHEN] Two credits of 50 are copied separately from the same invoice.
        // [THEN] The second credit refunds 20 to the gift account and 30 to the card.

        VerifySeparateCredits(70, false);
    end;

    [Test]
    procedure SeparateCreditsOnSecondPartialInvoice()
    begin
        // [SCENARIO] Credits against a second invoice cannot draw on the first invoice.
        // [GIVEN] A gift card paid 50 on the first invoice and 20 on the second.
        // [WHEN] Two credits of 50 are copied separately from the second invoice.
        // [THEN] Only the first credit can use the 20 allocated to that invoice.

        VerifySeparateCredits(20, true);
    end;

    [Test]
    procedure RepeatedCreditRejectsCardShortfall()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
    begin
        // [SCENARIO] A second credit cannot reuse an already refunded card amount.
        // [GIVEN] A credit of 40 has used part of a card payment of 70 alongside a gift payment of 30.
        PrepareSecondCredit("Sales Document Type"::"Credit Memo", false, CreditHeader, GiftAccount, CardAccount);

        // [WHEN] A full credit of 100 is attempted against the same invoice.
        asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);

        // [THEN] Posting fails for the missing 40 and leaves both copied amounts intact.
        _Assert.ExpectedError('No active refund payment covers the remaining amount of 40');
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", CreditHeader."Document Type");
        PaymentLine.SetRange("Document No.", CreditHeader."No.");
        PaymentLine.SetRange(Posted, false);
        PaymentLine.CalcSums(Amount);
        _Assert.AreEqual(100, PaymentLine.Amount, 'The failed credit must not consume either payment.');
    end;

    [Test]
    procedure DirectRefundKeepsManualBalancingAccount()
    var
        CreditHeader: Record "Sales Header";
        LibraryERM: Codeunit "Library - ERM";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        ManualAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        // [SCENARIO] An explicit balancing account remains in effect for the non-gift share.
        // [GIVEN] A mixed credit of 100 with a manually selected account unrelated to either payment.
        CreateMixedCredit("Sales Document Type"::"Credit Memo", true, true, 30, CreditHeader, GiftAccount, CardAccount);
        ManualAccount := LibraryERM.CreateGLAccountNoWithDirectPosting();
        CreditHeader.Validate("Bal. Account No.", ManualAccount);
        CreditHeader.Modify(true);

        // [WHEN] The credit is posted.
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);

        // [THEN] Only the gift share is redirected.
        AssertRefundAmount(CreditMemoNo, GiftAccount, 30);
        AssertRefundAmount(CreditMemoNo, ManualAccount, 70);
        AssertRefundAmount(CreditMemoNo, CardAccount, 0);
    end;

    [Test]
    procedure CardOnlyInvoiceKeepsOriginalPaymentId()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] Ordinary card payments do not acquire a direct refund identifier.
        // [GIVEN] An order paid entirely by card through the standard import.
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        LinkShopifyOrder(SalesHeader);
        UpdatePaymentLines(true, SalesHeader.RecordId(), '[' + CardSaleJson(100) + ']');

        // [WHEN] The order is invoiced.
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] The posted payment retains its original blank payment ID.
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.FindFirst();
        PaymentLine.TestField(Amount, 100);
        PaymentLine.TestField("Payment ID", '');
    end;

    [Test]
    procedure SeparateCreditsLimitCardBeforeGift()
    begin
        // [SCENARIO] Separate refunds respect the original card payment.
        // [GIVEN] A card payment of 70 followed by a direct gift payment of 30.
        // [WHEN] Two credit memos for 40 and 60 are copied separately from the same invoice.
        // [THEN] The card covers 40 and then 30. The gift account covers the final 30.

        VerifyCardFirstCredits("Sales Document Type"::"Credit Memo", false);
    end;

    [Test]
    procedure SeparateReturnsLimitCardBeforeGift()
    begin
        // [SCENARIO] Separate refunds respect the original card payment.
        // [GIVEN] A card payment of 70 followed by a direct gift payment of 30.
        // [WHEN] Two return orders for 40 and 60 are copied separately from the same invoice.
        // [THEN] The card covers 40 and then 30. The gift account covers the final 30.

        VerifyCardFirstCredits("Sales Document Type"::"Return Order", false);
    end;

    [Test]
    procedure SeparateCreditsLimitCardOnSecondInvoice()
    begin
        // [SCENARIO] Only the card share on the second invoice is refundable.
        // [GIVEN] The first invoice used 50 of a card payment of 120. The second used 70 and a gift payment of 30.
        // [WHEN] Two credit memos for 40 and 60 are copied separately from the second invoice.
        // [THEN] The card covers 40 and then 30. The gift account covers the final 30.

        VerifyCardFirstCredits("Sales Document Type"::"Credit Memo", true);
    end;

    [Test]
    procedure SeparateReturnsLimitCardOnSecondInvoice()
    begin
        // [SCENARIO] Only the card share on the second invoice is refundable.
        // [GIVEN] The first invoice used 50 of a card payment of 120. The second used 70 and a gift payment of 30.
        // [WHEN] Two return orders for 40 and 60 are copied separately from the second invoice.
        // [THEN] The card covers 40 and then 30. The gift account covers the final 30.

        VerifyCardFirstCredits("Sales Document Type"::"Return Order", true);
    end;

    [Test]
    procedure CreditAfterGiftDeletionLimitsCard()
    begin
        // [SCENARIO] Removing the gift payment cannot restore a previously refunded card amount.
        // [GIVEN] An invoice was paid by card for 70 and by gift card for 30. A first credit refunded 40 to the card.
        // [WHEN] The gift payment is deleted from a separate credit memo for 60.
        // [THEN] Posting fails without consuming the card. A retry for the remaining 30 succeeds.

        VerifyDeletedGiftCardLimit("Sales Document Type"::"Credit Memo", false);
    end;

    [Test]
    procedure ReturnAfterGiftDeletionLimitsCard()
    begin
        // [SCENARIO] Removing the gift payment cannot restore a previously refunded card amount.
        // [GIVEN] An invoice was paid by card for 70 and by gift card for 30. A first credit refunded 40 to the card.
        // [WHEN] The gift payment is deleted from a separate return order for 60.
        // [THEN] Posting fails without consuming the card. A retry for the remaining 30 succeeds.

        VerifyDeletedGiftCardLimit("Sales Document Type"::"Return Order", false);
    end;

    [Test]
    procedure CreditAfterGiftDeletionOnSecondInvoice()
    begin
        // [SCENARIO] Removing the gift payment cannot restore a previously refunded card amount.
        // [GIVEN] The second invoice used 70 of a card payment of 120 and a gift payment of 30. A first credit refunded 40 to the card.
        // [WHEN] The gift payment is deleted from a separate credit memo for 60.
        // [THEN] Posting fails without consuming the card. A retry for the remaining 30 succeeds.

        VerifyDeletedGiftCardLimit("Sales Document Type"::"Credit Memo", true);
    end;

    [Test]
    procedure ReturnAfterGiftDeletionOnSecondInvoice()
    begin
        // [SCENARIO] Removing the gift payment cannot restore a previously refunded card amount.
        // [GIVEN] The second invoice used 70 of a card payment of 120 and a gift payment of 30. A first credit refunded 40 to the card.
        // [WHEN] The gift payment is deleted from a separate return order for 60.
        // [THEN] Posting fails without consuming the card. A retry for the remaining 30 succeeds.

        VerifyDeletedGiftCardLimit("Sales Document Type"::"Return Order", true);
    end;

    local procedure VerifyCardFirstCredits(DocumentType: Enum "Sales Document Type"; SecondInvoice: Boolean)
    var
        CreditHeader: Record "Sales Header";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        PrepareSecondCredit(DocumentType, SecondInvoice, CreditHeader, GiftAccount, CardAccount);
        SetCreditAmount(CreditHeader, 60);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundAmount(CreditMemoNo, CardAccount, 30);
        AssertRefundAmount(CreditMemoNo, GiftAccount, 30);
    end;

    local procedure VerifyDeletedGiftCardLimit(DocumentType: Enum "Sales Document Type"; SecondInvoice: Boolean)
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        PrepareSecondCredit(DocumentType, SecondInvoice, CreditHeader, GiftAccount, CardAccount);
        SetCreditAmount(CreditHeader, 60);
        FindGiftPayment(CreditHeader, GiftAccount, PaymentLine);
        PaymentLine.Delete(true);
        CreditHeader.Get(DocumentType, CreditHeader."No.");

        asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);
        _Assert.ExpectedError('No active refund payment covers the remaining amount of 30');
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        PaymentLine.FindFirst();
        PaymentLine.TestField(Posted, false);
        PaymentLine.TestField(Amount, 70);

        CreditHeader.Get(DocumentType, CreditHeader."No.");
        SetCreditAmount(CreditHeader, 30);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundAmount(CreditMemoNo, CardAccount, 30);
        AssertRefundAmount(CreditMemoNo, GiftAccount, 0);
    end;

    local procedure PrepareSecondCredit(DocumentType: Enum "Sales Document Type"; SecondInvoice: Boolean; var CreditHeader: Record "Sales Header"; var GiftAccount: Code[20]; var CardAccount: Code[20])
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        FirstCredit: Record "Sales Header";
        PaymentMethod: Record "Payment Method";
        LibrarySales: Codeunit "Library - Sales";
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        PaymentMethod.Get('SPFYPMT');
        CardAccount := PaymentMethod."Bal. Account No.";
        _CardSaleTxnId := TransactionId(1);
        if SecondInvoice then begin
            SalesLine.Validate(Quantity, 3);
            SalesLine.Modify(true);
            ImportReceivedPayments(SalesHeader, GiftCardAndCardSaleJson(30, 120), GiftAccount);
            PostFirstPaymentInvoice(SalesHeader, SalesLine, CardAccount);
        end else
            ImportReceivedPayments(SalesHeader, GiftCardAndCardSaleJson(30, 70), GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 30);
        AssertPaymentDebit(InvoiceNo, CardAccount, 70);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, FirstCredit);
        SetCreditAmount(FirstCredit, 40);
        CreditMemoNo := LibrarySales.PostSalesDocument(FirstCredit, true, true);
        AssertRefundAmount(CreditMemoNo, CardAccount, 40);
        AssertRefundAmount(CreditMemoNo, GiftAccount, 0);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
    end;

    local procedure SetCreditAmount(CreditHeader: Record "Sales Header"; Amount: Decimal)
    var
        CreditLine: Record "Sales Line";
    begin
        CreditLine.SetRange("Document Type", CreditHeader."Document Type");
        CreditLine.SetRange("Document No.", CreditHeader."No.");
        CreditLine.FindFirst();
        CreditLine.Validate(Quantity, 1);
        CreditLine.Validate("Unit Price", Amount);
        CreditLine.Modify(true);
    end;

    [Test]
    procedure FullyCreditedGiftCannotBeReversedAgain()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] An invoice paid entirely by gift card cannot be credited twice.

        // [GIVEN] The original gift payment of 100 has been fully reversed.
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        ImportReceivedPayments(SalesHeader, GiftCardOnlyJson(100), GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, "Sales Document Type"::"Credit Memo", true, true, CreditHeader);
        AssertGiftRefundPosted(LibrarySales.PostSalesDocument(CreditHeader, true, true), GiftAccount);

        // [WHEN] A second full credit is copied from the same invoice and posted.
        Clear(CreditHeader);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, "Sales Document Type"::"Credit Memo", true, true, CreditHeader);
        asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);

        // [THEN] Posting fails because no payment covers the second 100.
        _Assert.ExpectedError('No active refund payment covers the remaining amount of 100');
    end;

    local procedure VerifySeparateCredits(GiftAmount: Decimal; SecondInvoice: Boolean)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        PaymentMethod: Record "Payment Method";
        LibrarySales: Codeunit "Library - Sales";
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
        GiftAccount: Code[20];
        FirstShare: Decimal;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        if SecondInvoice then begin
            SalesLine.Validate(Quantity, 3);
            SalesLine.Modify(true);
            ImportReceivedPayments(SalesHeader, GiftCardAndCardSaleJson(50 + GiftAmount, 100 - GiftAmount), GiftAccount);
            PostFirstPaymentInvoice(SalesHeader, SalesLine, GiftAccount);
        end else
            ImportReceivedPayments(SalesHeader, GiftCardAndCardSaleJson(GiftAmount, 100 - GiftAmount), GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        PaymentMethod.Get('SPFYPMT');
        FirstShare := GiftAmount;
        if FirstShare > 50 then
            FirstShare := 50;

        CreateCreditFromInvoice(SalesLine, InvoiceNo, "Sales Document Type"::"Credit Memo", true, true, CreditHeader);
        SetCreditQuantityToOne(CreditHeader);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundSplit(CreditMemoNo, GiftAccount, PaymentMethod."Bal. Account No.", FirstShare);

        Clear(CreditHeader);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, "Sales Document Type"::"Credit Memo", true, true, CreditHeader);
        SetCreditQuantityToOne(CreditHeader);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundSplit(CreditMemoNo, GiftAccount, PaymentMethod."Bal. Account No.", GiftAmount - FirstShare);
    end;

    [Test]
    procedure GiftRefundWithinPaymentTolerance()
    begin
        // [SCENARIO] Payment tolerance must not write off a small gift share.
        // [GIVEN] A gift share of 2.50 within a tolerance of 5 with warnings disabled.
        // [WHEN] The mixed credit memo is posted.
        // [THEN] The gift account receives 2.50 and the card receives 97.50.

        VerifyGiftRefundWithinTolerance(false);
    end;

    [Test]
    procedure GiftRefundDoesNotPromptForTolerance()
    begin
        // [SCENARIO] A gift refund within tolerance requires no confirmation.
        // [GIVEN] A gift share of 2.50 within a tolerance of 5 with warnings enabled.
        // [WHEN] The mixed credit memo is posted.
        // [THEN] The gift account receives 2.50 and the card receives 97.50.

        VerifyGiftRefundWithinTolerance(true);
    end;

    local procedure VerifyGiftRefundWithinTolerance(Warning: Boolean)
    var
        CreditHeader: Record "Sales Header";
        GeneralLedgerSetup: Record "General Ledger Setup";
        OriginalSetup: Record "General Ledger Setup";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateMixedCredit("Sales Document Type"::"Credit Memo", false, true, 2.5, CreditHeader, GiftAccount, CardAccount);
        GeneralLedgerSetup.Get();
        OriginalSetup := GeneralLedgerSetup;
        GeneralLedgerSetup."Payment Tolerance %" := 5;
        GeneralLedgerSetup."Max. Payment Tolerance Amount" := 5;
        GeneralLedgerSetup."Payment Tolerance Warning" := Warning;
        GeneralLedgerSetup.Modify();

        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        GeneralLedgerSetup.Get();
        GeneralLedgerSetup."Payment Tolerance %" := OriginalSetup."Payment Tolerance %";
        GeneralLedgerSetup."Max. Payment Tolerance Amount" := OriginalSetup."Max. Payment Tolerance Amount";
        GeneralLedgerSetup."Payment Tolerance Warning" := OriginalSetup."Payment Tolerance Warning";
        GeneralLedgerSetup.Modify();
        AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, 2.5, 100);
    end;

    [Test]
    procedure SkippedCardReportsUncoveredRefund()
    var
        CreditHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        CardAccount: Code[20];
    begin
        // [SCENARIO] A partial refund reports the gap left by a skipped card.

        // [GIVEN] A credit for 50 with a gift payment of 40 and the card excluded.
        CreateMixedCredit("Sales Document Type"::"Credit Memo", true, true, 40, CreditHeader, GiftAccount, CardAccount);
        SetCreditQuantityToOne(CreditHeader);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", CreditHeader."Document Type");
        PaymentLine.SetRange("Document No.", CreditHeader."No.");
        PaymentLine.SetRange("Account No.", CardAccount);
        PaymentLine.FindFirst();
        PaymentLine.Validate("Skip Posting", true);
        PaymentLine.Modify(true);

        // [WHEN] The credit memo is posted.
        asserterror LibrarySales.PostSalesDocument(CreditHeader, true, true);

        // [THEN] The error identifies the uncovered 10 and the card remains unposted.
        _Assert.ExpectedError('No active refund payment covers the remaining amount of 10');
        PaymentLine.Find();
        PaymentLine.TestField(Posted, false);
    end;

    [Test]
    procedure GiftCreditPreservesPartialVoucherAccount()
    begin
        // [SCENARIO] A partial retail voucher keeps its own refund account.
        // [GIVEN] A linked voucher covers 35 and a native gift card covers 65.
        // [WHEN] A credit memo reverses the full invoice.
        // [THEN] Only 65 goes to the gift account and 35 goes to the voucher account.

        VerifyVoucherRefund(true, "Sales Document Type"::"Credit Memo", 0);
    end;

    [Test]
    procedure GiftCreditPreservesDefaultVoucherAccount()
    begin
        // [SCENARIO] A default retail voucher keeps its own refund account.
        // [GIVEN] A linked voucher covers 35 and a native gift card covers 65.
        // [WHEN] A credit memo reverses the full invoice.
        // [THEN] Only 65 goes to the gift account and 35 goes to the voucher account.

        VerifyVoucherRefund(false, "Sales Document Type"::"Credit Memo", 0);
    end;

    [Test]
    procedure MixedCreditKeepsVoucherAndCardSeparate()
    begin
        // [SCENARIO] The balancing card must not absorb the retail voucher refund.
        // [GIVEN] An invoice paid with a retail voucher of 35, a native gift card of 45 and a card of 20.
        // [WHEN] A full credit memo is posted.
        // [THEN] The credit closes with 35, 45 and 20 on the original accounts.

        VerifyVoucherRefund(true, "Sales Document Type"::"Credit Memo", 20);
    end;

    [Test]
    procedure MixedReturnKeepsVoucherAndCardSeparate()
    begin
        // [SCENARIO] A return keeps the voucher, direct gift and card refunds separate.
        // [GIVEN] A default retail voucher covers 35, a native gift card covers 45 and a card covers 20.
        // [WHEN] The return order is received and invoiced.
        // [THEN] Each account reverses its original share and the credit memo closes.

        VerifyVoucherRefund(false, "Sales Document Type"::"Return Order", 20);
    end;

    [Test]
    procedure CreditSeparatesTwoVoucherTypes()
    begin
        // [SCENARIO] A direct gift refund preserves both retail voucher accounts.
        // [GIVEN] An invoice paid with a native gift card of 50 and two voucher types covering 30 and 20.
        // [WHEN] The full credit memo is posted.
        // [THEN] The gift account reverses 50 and the two voucher accounts reverse 30 and 20 respectively.

        VerifyTwoVoucherTypes("Sales Document Type"::"Credit Memo", 'XA', 'XD');
    end;

    [Test]
    procedure ReturnSeparatesTwoVoucherTypes()
    begin
        // [SCENARIO] A direct gift refund preserves both retail voucher accounts.
        // [GIVEN] An invoice paid with a native gift card of 50 and two voucher types covering 30 and 20.
        // [WHEN] The full return order is received and invoiced.
        // [THEN] The gift account reverses 50 and the two voucher accounts reverse 30 and 20 respectively.

        VerifyTwoVoucherTypes("Sales Document Type"::"Return Order", 'YA', 'YD');
    end;

    [Test]
    procedure CreditUsesVoucherAfterDeletingGift()
    begin
        // [SCENARIO] Removing the gift payment leaves the voucher as the only refund.
        // [GIVEN] An unapplied invoice paid with a native gift card of 35 and a retail voucher of 65.
        // [WHEN] The gift payment is deleted and the remaining 65 is posted on the credit memo.
        // [THEN] The voucher account receives 65 and the gift account receives nothing.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Credit Memo", 'XB', 65, false);
    end;

    [Test]
    procedure ReturnUsesVoucherAfterDeletingGift()
    begin
        // [SCENARIO] Removing the gift payment leaves the voucher as the only refund.
        // [GIVEN] An unapplied invoice paid with a native gift card of 35 and a retail voucher of 65.
        // [WHEN] The gift payment is deleted and the remaining 65 is invoiced on the return order.
        // [THEN] The voucher account receives 65 and the gift account receives nothing.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Return Order", 'YB', 65, false);
    end;

    [Test]
    procedure CreditReducesVoucherAfterDeletingGift()
    begin
        // [SCENARIO] A partial voucher refund keeps its account after deleting the gift payment.
        // [GIVEN] An invoice paid with a native gift card of 35 and a voucher of 65.
        // [WHEN] The gift payment is deleted, the voucher is reduced to 50 and the credit memo is posted for 50.
        // [THEN] The voucher account receives 50 and the gift account receives nothing.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Credit Memo", 'ZJ', 50, false);
    end;

    [Test]
    procedure ReturnReducesVoucherAfterDeletingGift()
    begin
        // [SCENARIO] A partial voucher refund keeps its account after deleting the gift payment.
        // [GIVEN] An invoice paid with a native gift card of 35 and a voucher of 65.
        // [WHEN] The gift payment is deleted, the voucher is reduced to 50 and the return order is invoiced for 50.
        // [THEN] The voucher account receives 50 and the gift account receives nothing.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Return Order", 'ZX', 50, false);
    end;

    [Test]
    procedure CorrectiveCreditRefundsVoucherAfterGiftDeletion()
    begin
        // [SCENARIO] A corrective credit memo restores the original voucher after the gift is removed.
        // [GIVEN] An invoice paid with a direct gift of 35 and a retail voucher of 65.
        // [WHEN] The gift is deleted and the corrective credit memo is posted for 65.
        // [THEN] The voucher regains 65 and only its account receives the reversal.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Credit Memo", 'L1', 65, true);
    end;

    [Test]
    procedure CorrectiveCreditPartlyRefundsVoucherAfterGiftDeletion()
    begin
        // [SCENARIO] A corrective credit memo restores the original voucher after the gift is removed.
        // [GIVEN] An invoice paid with a direct gift of 35 and a retail voucher of 65.
        // [WHEN] The gift is deleted and the corrective credit memo is posted for 50.
        // [THEN] The voucher regains 50 and only its account receives the reversal.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Credit Memo", 'L2', 50, true);
    end;

    [Test]
    procedure CorrectiveReturnRefundsVoucherAfterGiftDeletion()
    begin
        // [SCENARIO] A corrective return order restores the original voucher after the gift is removed.
        // [GIVEN] An invoice paid with a direct gift of 35 and a retail voucher of 65.
        // [WHEN] The gift is deleted and the corrective return order is posted for 65.
        // [THEN] The voucher regains 65 and only its account receives the reversal.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Return Order", 'M1', 65, true);
    end;

    [Test]
    procedure CorrectiveReturnPartlyRefundsVoucherAfterGiftDeletion()
    begin
        // [SCENARIO] A corrective return order restores the original voucher after the gift is removed.
        // [GIVEN] An invoice paid with a direct gift of 35 and a retail voucher of 65.
        // [WHEN] The gift is deleted and the corrective return order is posted for 50.
        // [THEN] The voucher regains 50 and only its account receives the reversal.

        VerifyVoucherAfterDeletingGift("Sales Document Type"::"Return Order", 'M2', 50, true);
    end;

    [Test]
    procedure CreditRefundsVoucherOnSecondInvoice()
    begin
        // [SCENARIO] A full voucher refund uses the voucher account on the second invoice.
        // [GIVEN] A voucher pays 50 on the first invoice and 65 on the second. A native gift card pays the remaining 35.
        // [WHEN] The gift payment is deleted and the credit memo is posted for 65.
        // [THEN] The voucher account receives 65 and the gift account receives nothing.

        VerifySecondInvoiceVoucherRefund("Sales Document Type"::"Credit Memo", 'QJ', 65, false);
    end;

    [Test]
    procedure ReturnRefundsVoucherOnSecondInvoice()
    begin
        // [SCENARIO] A full voucher refund uses the voucher account on the second invoice.
        // [GIVEN] A voucher pays 50 on the first invoice and 65 on the second. A native gift card pays the remaining 35.
        // [WHEN] The gift payment is deleted and the return order is invoiced for 65.
        // [THEN] The voucher account receives 65 and the gift account receives nothing.

        VerifySecondInvoiceVoucherRefund("Sales Document Type"::"Return Order", 'QK', 65, false);
    end;

    [Test]
    procedure CreditPartiallyRefundsVoucherOnSecondInvoice()
    begin
        // [SCENARIO] A partial voucher refund uses the voucher account on the second invoice.
        // [GIVEN] A voucher pays 50 on the first invoice and 65 on the second. A native gift card pays the remaining 35.
        // [WHEN] The gift payment is deleted and the credit memo is posted for 50.
        // [THEN] The voucher account receives 50 and the gift account receives nothing.

        VerifySecondInvoiceVoucherRefund("Sales Document Type"::"Credit Memo", 'QL', 50, false);
    end;

    [Test]
    procedure ReturnPartiallyRefundsVoucherOnSecondInvoice()
    begin
        // [SCENARIO] A partial voucher refund uses the voucher account on the second invoice.
        // [GIVEN] A voucher pays 50 on the first invoice and 65 on the second. A native gift card pays the remaining 35.
        // [WHEN] The gift payment is deleted and the return order is invoiced for 50.
        // [THEN] The voucher account receives 50 and the gift account receives nothing.

        VerifySecondInvoiceVoucherRefund("Sales Document Type"::"Return Order", 'QM', 50, false);
    end;

    [Test]
    procedure CorrectiveCreditRestoresVoucherOnSecondInvoice()
    begin
        // [SCENARIO] A corrective credit memo uses the voucher allocation from the second invoice.
        // [GIVEN] The first invoice consumed 50 from the voucher and the second used 65 plus a gift of 35.
        // [WHEN] The gift is deleted and 65 is refunded against the second invoice.
        // [THEN] Only the original voucher and its account receive 65.

        VerifySecondInvoiceVoucherRefund("Sales Document Type"::"Credit Memo", 'L3', 65, true);
    end;

    [Test]
    procedure CorrectiveReturnRestoresVoucherOnSecondInvoice()
    begin
        // [SCENARIO] A corrective return order uses the voucher allocation from the second invoice.
        // [GIVEN] The first invoice consumed 50 from the voucher and the second used 65 plus a gift of 35.
        // [WHEN] The gift is deleted and 50 is refunded against the second invoice.
        // [THEN] Only the original voucher and its account receive 50.

        VerifySecondInvoiceVoucherRefund("Sales Document Type"::"Return Order", 'M3', 50, true);
    end;

    [Test]
    procedure CreditMergesVouchersAfterDeletingGift()
    begin
        // [SCENARIO] Two vouchers of the same type are refunded together after deleting the gift payment.
        // [GIVEN] An invoice paid with a native gift card of 50 and two vouchers of the same type for 30 and 20.
        // [WHEN] The gift payment is deleted and the credit memo is posted for 50.
        // [THEN] The voucher account receives 50 and the gift account receives nothing.

        VerifyMergedVoucherRefund("Sales Document Type"::"Credit Memo", 'WJ');
    end;

    [Test]
    procedure ReturnMergesVouchersAfterDeletingGift()
    begin
        // [SCENARIO] Two vouchers of the same type are refunded together after deleting the gift payment.
        // [GIVEN] An invoice paid with a native gift card of 50 and two vouchers of the same type for 30 and 20.
        // [WHEN] The gift payment is deleted and the return order is invoiced for 50.
        // [THEN] The voucher account receives 50 and the gift account receives nothing.

        VerifyMergedVoucherRefund("Sales Document Type"::"Return Order", 'WX');
    end;

    local procedure VerifyVoucherRefund(PartialVoucher: Boolean; DocumentType: Enum "Sales Document Type"; CardAmount: Decimal)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        VoucherType: Record "NPR NpRv Voucher Type";
        PaymentMethod: Record "Payment Method";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
        ArchiveSeries: Code[3];
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        _GiftCardId := TransactionId(90);
        if CardAmount > 0 then
            if PartialVoucher then
                ArchiveSeries := 'VP'
            else
                ArchiveSeries := 'VD';
        CreateLinkedRefundVoucher(PartialVoucher, _GiftCardId, 35, ArchiveSeries, VoucherType);
        ImportReceivedPayments(SalesHeader, TwoGiftPaymentsJson(CardAmount), GiftAccount);
        _Assert.AreEqual(35, OrderVoucherReservation(SalesHeader."No."), 'The linked voucher must cover 35.');
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 65 - CardAmount);
        if CardAmount > 0 then begin
            PaymentMethod.Get('SPFYPMT');
            AssertPaymentDebit(InvoiceNo, PaymentMethod."Bal. Account No.", CardAmount);
        end;

        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        AssertRefundAmount(CreditMemoNo, GiftAccount, 65 - CardAmount);
        AssertRefundAmount(CreditMemoNo, VoucherType."Account No.", 35);
        if CardAmount > 0 then
            AssertRefundAmount(CreditMemoNo, PaymentMethod."Bal. Account No.", CardAmount);
        AssertGiftRefundPosted(CreditMemoNo, GiftAccount);
    end;

    local procedure VerifyTwoVoucherTypes(DocumentType: Enum "Sales Document Type"; PartialSeries: Code[3]; DefaultSeries: Code[3])
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        PartialVoucherType: Record "NPR NpRv Voucher Type";
        DefaultVoucherType: Record "NPR NpRv Voucher Type";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
        Transactions: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        _GiftCardId := TransactionId(90);
        CreateLinkedRefundVoucher(true, _GiftCardId, 30, PartialSeries, PartialVoucherType);
        Transactions := '[' + GiftCardSaleJson(30);
        _GiftCardId := TransactionId(91);
        CreateLinkedRefundVoucher(false, _GiftCardId, 20, DefaultSeries, DefaultVoucherType);
        _Assert.AreNotEqual(PartialVoucherType."Account No.", DefaultVoucherType."Account No.", 'The vouchers must use distinct accounts.');
        Transactions += ',' + GiftCardSaleJson(20).Replace(_GiftCardTxnId, TransactionId(16));
        Transactions += ',' + GiftCardSaleJson(50).Replace(_GiftCardTxnId, TransactionId(19)).Replace(_GiftCardId, '2381008') + ']';
        ImportReceivedPayments(SalesHeader, Transactions, GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 50);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);

        AssertRefundAmount(CreditMemoNo, GiftAccount, 50);
        AssertRefundAmount(CreditMemoNo, PartialVoucherType."Account No.", 30);
        AssertRefundAmount(CreditMemoNo, DefaultVoucherType."Account No.", 20);
        AssertGiftRefundPosted(CreditMemoNo, GiftAccount);
    end;

    local procedure VerifyVoucherAfterDeletingGift(DocumentType: Enum "Sales Document Type"; ArchiveSeries: Code[3]; RefundAmount: Decimal; Correction: Boolean)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        VoucherType: Record "NPR NpRv Voucher Type";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
        NativeGift: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        _GiftCardId := TransactionId(90);
        CreateLinkedRefundVoucher(true, _GiftCardId, 65, ArchiveSeries, VoucherType);
        NativeGift := GiftCardSaleJson(35).Replace(_GiftCardTxnId, TransactionId(19)).Replace(_GiftCardId, '2381008');
        ImportReceivedPayments(SalesHeader, '[' + GiftCardSaleJson(65) + ',' + NativeGift + ']', GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 35);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        VerifyVoucherOnlyRefund(CreditHeader, GiftAccount, VoucherType."Account No.", RefundAmount, Correction);
    end;

    local procedure VerifySecondInvoiceVoucherRefund(DocumentType: Enum "Sales Document Type"; ArchiveSeries: Code[3]; RefundAmount: Decimal; Correction: Boolean)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        VoucherType: Record "NPR NpRv Voucher Type";
        VoucherPayment: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
        FirstInvoiceNo: Code[20];
        NativeGift: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        SalesLine.Validate(Quantity, 3);
        SalesLine.Modify(true);
        _GiftCardId := TransactionId(90);
        CreateLinkedRefundVoucher(true, _GiftCardId, 115, ArchiveSeries, VoucherType);
        NativeGift := GiftCardSaleJson(35).Replace(_GiftCardTxnId, TransactionId(19)).Replace(_GiftCardId, '2381008');
        ImportReceivedPayments(SalesHeader, '[' + GiftCardSaleJson(115) + ',' + NativeGift + ']', GiftAccount);

        SalesLine.Validate("Qty. to Ship", 1);
        SalesLine.Validate("Qty. to Invoice", 1);
        SalesLine.Modify(true);
        FirstInvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        VoucherPayment.SetRange("Document Table No.", Database::"Sales Invoice Header");
        VoucherPayment.SetRange("Payment Type", VoucherPayment."Payment Type"::Voucher);
        VoucherPayment.SetRange("Document No.", FirstInvoiceNo);
        VoucherPayment.FindFirst();
        VoucherPayment.TestField(Amount, 50);

        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        SalesLine.Find();
        SalesLine.Validate("Qty. to Ship", 2);
        SalesLine.Validate("Qty. to Invoice", 2);
        SalesLine.Modify(true);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        VoucherPayment.SetRange("Document No.", InvoiceNo);
        VoucherPayment.FindFirst();
        VoucherPayment.TestField(Amount, 65);
        VoucherPayment.TestField("Last Posting No.", FirstInvoiceNo);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 35);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);
        VerifyVoucherOnlyRefund(CreditHeader, GiftAccount, VoucherType."Account No.", RefundAmount, Correction);
    end;

    local procedure VerifyVoucherOnlyRefund(CreditHeader: Record "Sales Header"; GiftAccount: Code[20]; VoucherAccount: Code[20]; RefundAmount: Decimal; Correction: Boolean)
    var
        Voucher: Record "NPR NpRv Voucher";
        CreditLine: Record "Sales Line";
        GiftPayment: Record "NPR Magento Payment Line";
        VoucherPayment: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        CreditMemoNo: Code[20];
    begin
        if Correction then begin
            CreditHeader.Validate(Correction, true);
            CreditHeader.Modify(true);
        end;
        FindGiftPayment(CreditHeader, GiftAccount, GiftPayment);
        GiftPayment.TestField(Amount, 35);
        GiftPayment.Delete(true);
        if RefundAmount < 65 then begin
            VoucherPayment.SetRange("Document Table No.", Database::"Sales Header");
            VoucherPayment.SetRange("Document Type", CreditHeader."Document Type");
            VoucherPayment.SetRange("Document No.", CreditHeader."No.");
            VoucherPayment.SetRange("Payment Type", VoucherPayment."Payment Type"::Voucher);
            VoucherPayment.FindFirst();
            VoucherPayment.TestField(Amount, 65);
            VoucherPayment.Validate(Amount, RefundAmount);
            VoucherPayment.Modify(true);
        end;
        CreditLine.SetRange("Document Type", CreditHeader."Document Type");
        CreditLine.SetRange("Document No.", CreditHeader."No.");
        CreditLine.FindFirst();
        CreditLine.Validate(Quantity, 1);
        CreditLine.Validate("Unit Price", RefundAmount);
        CreditLine.Modify(true);
        CreditHeader.Get(CreditHeader."Document Type", CreditHeader."No.");
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);

        AssertRefundAmount(CreditMemoNo, GiftAccount, 0);
        AssertRefundAmount(CreditMemoNo, VoucherAccount, RefundAmount);
        if Correction then begin
            Voucher.Get(CopyStr(_GiftCardId, 1, MaxStrLen(Voucher."No.")));
            Voucher.CalcFields(Amount);
            _Assert.AreEqual(RefundAmount, Voucher.Amount, 'The original voucher must regain the refunded amount.');
        end;
    end;

    local procedure VerifyMergedVoucherRefund(DocumentType: Enum "Sales Document Type"; ArchiveSeries: Code[3])
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CreditHeader: Record "Sales Header";
        VoucherType: Record "NPR NpRv Voucher Type";
        GiftPayment: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        GiftAccount: Code[20];
        InvoiceNo: Code[20];
        CreditMemoNo: Code[20];
        Transactions: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, GiftAccount);
        _GiftCardId := TransactionId(90);
        CreateLinkedRefundVoucher(true, _GiftCardId, 30, ArchiveSeries, VoucherType);
        Transactions := '[' + GiftCardSaleJson(30);
        _GiftCardId := TransactionId(91);
        LinkVoucherToShopify(VoucherType, _GiftCardId, 20);
        Transactions += ',' + GiftCardSaleJson(20).Replace(_GiftCardTxnId, TransactionId(16));
        Transactions += ',' + GiftCardSaleJson(50).Replace(_GiftCardTxnId, TransactionId(19)).Replace(_GiftCardId, '2381008') + ']';
        ImportReceivedPayments(SalesHeader, Transactions, GiftAccount);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        AssertPaymentDebit(InvoiceNo, GiftAccount, 50);

        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, true, CreditHeader);

        FindGiftPayment(CreditHeader, GiftAccount, GiftPayment);
        GiftPayment.Delete(true);
        SetCreditQuantityToOne(CreditHeader);
        CreditHeader.Get(DocumentType, CreditHeader."No.");
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);

        AssertRefundAmount(CreditMemoNo, GiftAccount, 0);
        AssertRefundAmount(CreditMemoNo, VoucherType."Account No.", 50);
    end;

    local procedure CreateLinkedRefundVoucher(PartialVoucher: Boolean; ShopifyId: Text[30]; Amount: Decimal; ArchiveSeries: Code[3]; var VoucherType: Record "NPR NpRv Voucher Type")
    var
        ReturnVoucherType: Record "NPR NpRv Ret. Vouch. Type";
        LibraryERM: Codeunit "Library - ERM";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        if PartialVoucher then
            LibraryPOSMasterData.CreatePartialVoucherType(VoucherType, false)
        else begin
            LibraryPOSMasterData.CreateDefaultVoucherType(VoucherType, false);
            if not ReturnVoucherType.Get(VoucherType.Code) then
                LibraryPOSMasterData.CreateReturnVoucherType(VoucherType.Code, VoucherType.Code);
        end;
        if ArchiveSeries <> '' then begin
            VoucherType."Arch. No. Series" := LibraryERM.CreateNoSeriesCode(ArchiveSeries);
            VoucherType.Modify();
        end;
        LinkVoucherToShopify(VoucherType, ShopifyId, Amount);
    end;

    local procedure LinkVoucherToShopify(VoucherType: Record "NPR NpRv Voucher Type"; ShopifyId: Text[30]; Amount: Decimal)
    var
        Voucher: Record "NPR NpRv Voucher";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
    begin
        LibrarySpfyVoucher.CreateVoucher(CopyStr(ShopifyId, 1, MaxStrLen(Voucher."No.")), VoucherType.Code, ShopifyId, Amount, Voucher);
        Voucher."Account No." := VoucherType."Account No.";
        Voucher.Modify();
        AssignedIDMgt.AssignShopifyID(Voucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyId, false);
    end;

    local procedure AssertRefundSplit(CreditMemoNo: Code[20]; GiftAccount: Code[20]; CardAccount: Code[20]; GiftAmount: Decimal)
    begin
        AssertRefundSplit(CreditMemoNo, GiftAccount, CardAccount, GiftAmount, 50);
    end;

    local procedure AssertRefundSplit(CreditMemoNo: Code[20]; GiftAccount: Code[20]; OtherAccount: Code[20]; GiftAmount: Decimal; TotalAmount: Decimal)
    begin
        AssertRefundAmount(CreditMemoNo, GiftAccount, GiftAmount);
        AssertRefundAmount(CreditMemoNo, OtherAccount, TotalAmount - GiftAmount);
        if GiftAmount > 0 then
            AssertGiftRefundPosted(CreditMemoNo, GiftAccount);
    end;

    local procedure AssertRefundAmount(CreditMemoNo: Code[20]; AccountNo: Code[20]; ExpectedAmount: Decimal)
    var
        GLEntry: Record "G/L Entry";
        RefundAmountErr: Label 'Refund on account %1.', Comment = '%1 = G/L account number';
    begin
        GLEntry.SetRange("Document No.", CreditMemoNo);
        GLEntry.SetRange("G/L Account No.", AccountNo);
        GLEntry.CalcSums(Amount);
        _Assert.AreEqual(-ExpectedAmount, GLEntry.Amount, StrSubstNo(RefundAmountErr, AccountNo));
    end;

    local procedure CreateMixedCredit(DocumentType: Enum "Sales Document Type"; CardFirst: Boolean; DirectGift: Boolean; GiftAmount: Decimal; var CreditHeader: Record "Sales Header"; var AccountNo: Code[20]; var CardAccount: Code[20])
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentMethod: Record "Payment Method";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        InvoiceNo: Code[20];
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        if CardFirst then
            _CardSaleTxnId := TransactionId(1);
        ImportReceivedPayments(SalesHeader, '[' + GiftCardSaleJson(GiftAmount) + ',' + CardSaleJson(100 - GiftAmount) + ']', AccountNo);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        PaymentMethod.Get('SPFYPMT');
        CardAccount := PaymentMethod."Bal. Account No.";
        AssertPaymentDebit(InvoiceNo, AccountNo, GiftAmount);
        AssertPaymentDebit(InvoiceNo, CardAccount, 100 - GiftAmount);
        CreateCreditFromInvoice(SalesLine, InvoiceNo, DocumentType, true, DirectGift, CreditHeader);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", DocumentType);
        PaymentLine.SetRange("Document No.", CreditHeader."No.");
        PaymentLine.FindFirst();
        if CardFirst then
            _Assert.AreEqual(CardAccount, PaymentLine."Account No.", 'The card must be first.')
        else
            _Assert.AreEqual(AccountNo, PaymentLine."Account No.", 'The gift card must be first.');
    end;

    local procedure VerifyMixedCredit(DocumentType: Enum "Sales Document Type"; CardFirst: Boolean; DirectGift: Boolean)
    var
        CreditHeader: Record "Sales Header";
        GLEntry: Record "G/L Entry";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        CardAccount: Code[20];
        CreditMemoNo: Code[20];
    begin
        CreateMixedCredit(DocumentType, CardFirst, DirectGift, 35, CreditHeader, AccountNo, CardAccount);
        CreditMemoNo := LibrarySales.PostSalesDocument(CreditHeader, true, true);
        GLEntry.SetRange("Document No.", CreditMemoNo);
        GLEntry.SetRange("G/L Account No.", AccountNo);
        GLEntry.CalcSums(Amount);
        if not DirectGift then begin
            _Assert.AreEqual(-100, GLEntry.Amount, 'Standard posting must keep the full refund on the balancing account.');
            exit;
        end;
        _Assert.AreEqual(-35, GLEntry.Amount, 'Only the gift share must be reversed on the gift account.');
        GLEntry.SetRange("G/L Account No.", CardAccount);
        GLEntry.CalcSums(Amount);
        _Assert.AreEqual(-65, GLEntry.Amount, 'Only the card share must be reversed on the card account.');
        AssertGiftRefundPosted(CreditMemoNo, AccountNo);
    end;

    local procedure AssertGiftRefundPosted(CreditMemoNo: Code[20]; AccountNo: Code[20])
    var
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document No.", CreditMemoNo);
        PaymentLine.SetRange("Account No.", AccountNo);
        PaymentLine.FindFirst();
        _Assert.IsTrue(PaymentLine.Posted, 'The refund must be posted.');
        PaymentLine.TestField("Date Refunded", PaymentLine."Posting Date");
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::"Credit Memo");
        CustLedgerEntry.SetRange("Document No.", CreditMemoNo);
        CustLedgerEntry.FindFirst();
        _Assert.IsFalse(CustLedgerEntry.Open, 'The refunds must settle the credit memo.');
    end;

    local procedure CreateCreditFromInvoice(SalesLine: Record "Sales Line"; InvoiceNo: Code[20]; DocumentType: Enum "Sales Document Type"; Balanced: Boolean; DirectGift: Boolean; var CreditHeader: Record "Sales Header")
    var
        CreditLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        MagentoPmtMgt: Codeunit "NPR Magento Pmt. Mgt.";
        LibrarySales: Codeunit "Library - Sales";
    begin
        LibrarySales.CreateSalesHeader(CreditHeader, DocumentType, SalesLine."Sell-to Customer No.");
        CreditHeader.Validate("Prices Including VAT", true);
        CreditHeader.Modify(true);
        LibrarySales.CreateSalesLine(CreditLine, CreditHeader, CreditLine.Type::Item, SalesLine."No.", 2);
        CreditLine.Validate("Unit Price", 50);
        CreditLine.Modify(true);
        if not DirectGift then begin
            PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
            PaymentLine.SetRange("Document No.", InvoiceNo);
            PaymentLine.ModifyAll("External Payment Type", '');
        end;
        MagentoPmtMgt.CopyRefundPaymentLines("Sales Document Type From"::"Posted Invoice", InvoiceNo, CreditHeader);
        if not Balanced then begin
            Clear(CreditHeader."Bal. Account Type");
            Clear(CreditHeader."Bal. Account No.");
            CreditHeader.Modify(true);
        end;
    end;

    [Test]
    procedure PartialGiftCaptureKeepsUnsettledAmount()
    begin
        // [SCENARIO] A partial gift capture preserves the unsettled authorization.
        // [GIVEN] An open authorization of 100.
        // [WHEN] A gift capture of 40 is imported twice.
        // [THEN] The gift card covers 40 and the remaining 60 stays authorized.

        VerifyPartialGiftCapture(false, false, 40, 60);
    end;

    [Test]
    procedure GiftCaptureAlreadyOnInvoiceIsNotAllocatedAgain()
    begin
        // [SCENARIO] An invoiced capture must not consume the open balance again.
        // [GIVEN] The invoice has captured 50 of an authorization of 100.
        // [WHEN] A gift capture of 50 is imported twice.
        // [THEN] Only the open 50 remains on the order.

        VerifyPartialGiftCapture(true, true, 0, 50);
    end;

    [Test]
    procedure UncapturedInvoiceDoesNotConsumeOpenGiftCapture()
    begin
        // [SCENARIO] An uncaptured invoice does not consume a gift capture.
        // [GIVEN] The invoice holds 50 of an authorization of 100 without capturing it.
        // [WHEN] A gift capture of 40 is imported twice.
        // [THEN] The order retains the gift payment of 40 and an open authorization of 10.

        VerifyPartialGiftCapture(true, false, 40, 10);
    end;

    local procedure VerifyPartialGiftCapture(InvoiceFirst: Boolean; InvoiceCaptured: Boolean; ExpectedGiftAmount: Decimal; ExpectedOpenAmount: Decimal)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        Assigned: Codeunit "NPR Spfy Assigned ID Mgt.";
        LibrarySales: Codeunit "Library - Sales";
        Transactions: Text;
        AccountNo: Code[20];
        InvoiceNo: Code[20];
        Captured: Decimal;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        EnsureGiftPaymentMapping();
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 100).Replace(_GatewayLbl, 'gift_card') + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        Captured := 40;
        if InvoiceFirst then begin
            SalesLine.Validate("Qty. to Ship", 1);
            SalesLine.Validate("Qty. to Invoice", 1);
            SalesLine.Modify(true);
            InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
            SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
            PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
            PaymentLine.SetRange("Document No.", InvoiceNo);
            PaymentLine.FindFirst();
            _Assert.AreEqual(50, PaymentLine.Amount, 'First invoice split');
            _Assert.AreEqual(_CapturedAuthorizationTxnId, Assigned.GetAssignedShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'First invoice ID');
            PaymentLine.TestField("Date Captured", 0D);
            if InvoiceCaptured then begin
                Captured := PaymentLine.Amount;
                PaymentLine."Date Captured" := WorkDate();
                PaymentLine.Modify();
            end;
        end;
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 100 - Captured).Replace(_GatewayLbl, 'gift_card') + ',' + GiftCaptureJson(Captured) + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        AssertGiftAndOpenAmounts(SalesHeader, ExpectedGiftAmount, ExpectedOpenAmount);
    end;

    [Test]
    procedure InvoiceChargeMatchesSecondGiftCapture()
    begin
        // [SCENARIO] Charge ID matches the second capture.
        // [GIVEN] An invoice uses a gift of 40 and a recorded capture of 10.
        // [WHEN] Shopify returns the capture of 10 after the capture of 40 on each import.
        // [THEN] Only the open authorization of 50 remains on the order.

        VerifyInvoiceGiftCapture(false, false, false);
    end;

    [Test]
    procedure InvoiceChargeMatchesFirstGiftCapture()
    begin
        // [SCENARIO] Charge ID matches the first capture.
        // [GIVEN] An invoice uses a gift of 40 and a recorded capture of 10.
        // [WHEN] Shopify returns the capture of 10 before the capture of 40 on each import.
        // [THEN] Only the open authorization of 50 remains on the order.

        VerifyInvoiceGiftCapture(true, false, false);
    end;

    [Test]
    procedure PendingInvoiceChargeMatchesGiftCapture()
    begin
        // [SCENARIO] A pending charge reserves its matching capture.
        // [GIVEN] An invoice uses a gift of 40 and a pending charge of 10.
        // [WHEN] Shopify returns the capture of 10 after the capture of 40 on each import.
        // [THEN] Only the open authorization of 50 remains on the order.

        VerifyInvoiceGiftCapture(false, true, false);
    end;

    [Test]
    procedure InvoiceWithoutChargeSkipsPreviouslyInvoicedGift()
    begin
        // [SCENARIO] A missing charge ID does not duplicate the invoiced gift payment.
        // [GIVEN] An invoice uses a gift of 40 and a capture of 10 without a charge ID.
        // [WHEN] Shopify returns the capture of 10 after the capture of 40 on each import.
        // [THEN] Only the open authorization of 50 remains on the order.

        VerifyInvoiceGiftCapture(false, false, true);
    end;

    [Test]
    procedure InvoiceWithoutChargeSkipsEarlierGiftInReverseOrder()
    begin
        // [SCENARIO] Reversing capture order does not allocate an invoiced gift twice.
        // [GIVEN] An invoice uses a gift of 40 and a capture of 10 without a charge ID.
        // [WHEN] Shopify returns the capture of 10 before the capture of 40 on each import.
        // [THEN] Only the open authorization of 50 remains on the order.

        VerifyInvoiceGiftCapture(true, false, true);
    end;

    local procedure VerifyInvoiceGiftCapture(InvoiceCaptureFirst: Boolean; Pending: Boolean; MissingChargeID: Boolean)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        Assigned: Codeunit "NPR Spfy Assigned ID Mgt.";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
        ChargeID: Text[30];
        AdminCapture: Text;
        InvoiceCapture: Text;
        Transactions: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        EnsureGiftPaymentMapping();
        AdminCapture := GiftCaptureJson(40);
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 60).Replace(_GatewayLbl, 'gift_card') + ',' + AdminCapture + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);

        SalesLine.Validate("Qty. to Ship", 1);
        SalesLine.Validate("Qty. to Invoice", 1);
        SalesLine.Modify(true);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        AssertPaymentDebit(InvoiceNo, AccountNo, 40);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        PaymentLine.FindFirst();
        _Assert.AreEqual(10, PaymentLine.Amount, 'The invoice takes 10 from the authorization.');
        _Assert.AreEqual(_CapturedAuthorizationTxnId, Assigned.GetAssignedShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'The invoice must reference the authorization.');
        ChargeID := TransactionId(19);
        if MissingChargeID then
            SetGiftCapture(PaymentLine, '', false)
        else
            SetGiftCapture(PaymentLine, ChargeID, Pending);

        InvoiceCapture := GiftCaptureJson(10).Replace(_GiftCardTxnId, ChargeID);
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 50).Replace(_GatewayLbl, 'gift_card') + ',';
        if InvoiceCaptureFirst then
            Transactions += InvoiceCapture + ',' + AdminCapture + ']'
        else
            Transactions += AdminCapture + ',' + InvoiceCapture + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        AssertGiftAndOpenAmounts(SalesHeader, 0, 50);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        AssertGiftAndOpenAmounts(SalesHeader, 0, 50);
    end;

    [Test]
    procedure GiftCaptureOnOrderIsNotAllocatedAgain()
    begin
        // [SCENARIO] An order capture must not create another gift payment.
        // [GIVEN] A recorded gift charge of 35 and a card authorization of 65.
        // [WHEN] The settled gift authorization is imported twice.
        // [THEN] The recorded charge remains 35 and the card stays open for 65.

        VerifyOrderGiftCapture(false, 0);
    end;

    [Test]
    procedure PendingOrderChargeLeavesCardAmountOnInvoice()
    begin
        // [SCENARIO] A pending gift charge keeps the card share intact.
        // [GIVEN] A pending gift charge of 35 and a card authorization of 65.
        // [WHEN] The charge is confirmed and the invoice is posted.
        // [THEN] The invoice assigns 65 to the card without a duplicate gift debit.

        VerifyOrderGiftCapture(true, 0);
    end;

    [Test]
    procedure RefundOfRecordedGiftCaptureKeepsCard()
    begin
        // [SCENARIO] A partial gift refund reduces the recorded capture only.
        // [GIVEN] A recorded gift charge of 35 and a card authorization of 65.
        // [WHEN] The order is reduced by 10 and the gift refund is imported twice.
        // [THEN] The existing charge falls to 25 and the card stays open for 65.

        VerifyOrderGiftCapture(false, 10);
    end;

    [Test]
    procedure FullRefundOfRecordedGiftKeepsCard()
    begin
        // [SCENARIO] A full gift refund preserves the unrelated card authorization.
        // [GIVEN] A recorded gift charge of 35 and a card authorization of 65.
        // [WHEN] The order is reduced by 35 and the gift refund is imported twice.
        // [THEN] No gift amount remains and the card stays open for 65.

        VerifyOrderGiftCapture(false, 35);
    end;

    [Test]
    procedure PendingGiftRefundPreservesCard()
    begin
        // [SCENARIO] A refund can reach BC before the gift capture is confirmed locally.
        // [GIVEN] A pending gift charge of 35 and a separate card authorization of 65.
        // [WHEN] Shopify reports a refund of 10 twice before confirmation and invoicing.
        // [THEN] The invoice allocates 25 to the original charge and 65 to the card.

        VerifyOrderGiftCapture(true, 10);
    end;

    [Test]
    procedure FullPendingGiftRefundPreservesCard()
    begin
        // [SCENARIO] A fully refunded pending charge must not reduce an unrelated card payment.
        // [GIVEN] A pending gift charge of 35 and a card authorization of 65.
        // [WHEN] The full gift refund is imported twice before confirmation and invoicing.
        // [THEN] Only the card contributes to the invoice and its full 65 is retained.

        VerifyOrderGiftCapture(true, 35);
    end;

    [Test]
    procedure RecordedGiftRefundKeepsOrderTotal()
    begin
        // [SCENARIO] A Shopify refund only reduces a recorded gift capture by the excess over the order.
        // [GIVEN] A gift capture of 100, a refund of 30 and an order still worth 100.
        // [WHEN] The payment import runs twice.
        // [THEN] The invoice retains 100 on the original capture with no duplicate payment.

        VerifyGiftCaptureExcess(100, false);
    end;

    [Test]
    procedure RecordedGiftRefundCutsOnlyExcess()
    begin
        // [SCENARIO] A Shopify refund only reduces a recorded gift capture by the excess over the order.
        // [GIVEN] A gift capture of 100, a refund of 30 and an order reduced to 90.
        // [WHEN] The payment import runs twice.
        // [THEN] The invoice retains 90 on the original capture with no duplicate payment.

        VerifyGiftCaptureExcess(90, false);
    end;

    [Test]
    procedure PendingGiftRefundKeepsOrderTotal()
    begin
        // [SCENARIO] A Shopify refund only reduces a pending gift capture by the excess over the order.
        // [GIVEN] A gift capture of 100, a refund of 30 and an order still worth 100.
        // [WHEN] The payment import runs twice and the capture is confirmed.
        // [THEN] The invoice retains 100 on the original capture with no duplicate payment.

        VerifyGiftCaptureExcess(100, true);
    end;

    [Test]
    procedure PendingGiftRefundCutsOnlyExcess()
    begin
        // [SCENARIO] A Shopify refund only reduces a pending gift capture by the excess over the order.
        // [GIVEN] A gift capture of 100, a refund of 30 and an order reduced to 90.
        // [WHEN] The payment import runs twice and the capture is confirmed.
        // [THEN] The invoice retains 90 on the original capture with no duplicate payment.

        VerifyGiftCaptureExcess(90, true);
    end;

    local procedure VerifyGiftCaptureExcess(OrderAmount: Decimal; Pending: Boolean)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySales: Codeunit "Library - Sales";
        AccountNo: Code[20];
        InvoiceNo: Code[20];
        Transactions: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        EnsureGiftPaymentMapping();
        ImportReceivedPayments(SalesHeader, '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 100).Replace(_GatewayLbl, 'gift_card') + ']', AccountNo);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.FindFirst();
        PaymentLine.TestField(Amount, 100);
        SetGiftCapture(PaymentLine, _GiftCardTxnId, Pending);

        SalesLine.Validate("Unit Price", OrderAmount / SalesLine.Quantity);
        SalesLine.Modify(true);
        Transactions := '[' + AuthorizationJson(_CapturedAuthorizationTxnId, 100, 0).Replace(_GatewayLbl, 'gift_card') + ',' + GiftCaptureJson(100) + ',' +
            RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', 30).Replace('"kind":"SALE"', '"kind":"CAPTURE"') + ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        _Assert.AreEqual(1, PaymentLine.Count(), 'Reimport must retain a single capture.');
        PaymentLine.FindFirst();
        PaymentLine.TestField("Charge ID", _GiftCardTxnId);
        PaymentLine.TestField(Amount, OrderAmount);
        if Pending then
            SetGiftCapture(PaymentLine, _GiftCardTxnId, false);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        _Assert.AreEqual(OrderAmount, InvoiceLineAmountForTransaction(InvoiceNo, _CapturedAuthorizationTxnId), 'The captured line must cover the invoice.');
    end;

    local procedure VerifyOrderGiftCapture(Pending: Boolean; RefundAmount: Decimal)
    var
        LibrarySales: Codeunit "Library - Sales";
        InvoiceNo: Code[20];
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        AccountNo: Code[20];
        Transactions: Text;
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        EnsureGiftPaymentMapping();
        ImportReceivedPayments(SalesHeader, '[' + GiftAuthorizationJson(35) + ',' + AuthorizationJson(65) + ']', AccountNo);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange(Amount, 35);
        PaymentLine.FindFirst();
        SetGiftCapture(PaymentLine, _GiftCardTxnId, Pending);

        Transactions := '[' + GiftAuthorizationJson(0) + ',' + GiftCaptureJson(35) + ',' + AuthorizationJson(65);
        if RefundAmount > 0 then begin
            SalesLine.Validate("Unit Price", (100 - RefundAmount) / SalesLine.Quantity);
            SalesLine.Modify(true);
            Transactions += ',' + RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', RefundAmount).Replace('"kind":"SALE"', '"kind":"CAPTURE"');
        end;
        Transactions += ']';
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        if Pending then begin
            ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
            PaymentLine.SetRange(Amount);
            PaymentLine.Find();
            PaymentLine.TestField("Capture Requested", true);
            PaymentLine.TestField("Date Captured", 0D);
            PaymentLine.TestField("Charge ID", _GiftCardTxnId);
            SetGiftCapture(PaymentLine, _GiftCardTxnId, false);
            InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
            _Assert.AreEqual(65, InvoiceLineAmountForTransaction(InvoiceNo, _AuthorizationTxnId), 'The card must retain its full share after confirmation.');
            _Assert.AreEqual(35 - RefundAmount, InvoiceLineAmountForTransaction(InvoiceNo, _CapturedAuthorizationTxnId), 'Only the net gift charge belongs on the invoice.');
            AssertPaymentDebit(InvoiceNo, AccountNo, 0);
            exit;
        end;

        AssertGiftAndOpenAmounts(SalesHeader, 0, 65);
        ImportReceivedPayments(SalesHeader, Transactions, AccountNo);
        AssertGiftAndOpenAmounts(SalesHeader, 0, 65);
        PaymentLine.SetRange(Amount);
        PaymentLine.SetRange("Charge ID", _GiftCardTxnId);
        PaymentLine.CalcSums(Amount);
        _Assert.AreEqual(35 - RefundAmount, PaymentLine.Amount, 'Only the net gift capture should remain on the order.');
    end;

    local procedure SetGiftCapture(var PaymentLine: Record "NPR Magento Payment Line"; ChargeID: Text[30]; Pending: Boolean)
    begin
        PaymentLine.TestField("Date Captured", 0D);
        PaymentLine."Charge ID" := ChargeID;
        if Pending then
            PaymentLine."Capture Requested" := true
        else
            PaymentLine."Date Captured" := WorkDate();
        PaymentLine.Modify();
    end;

    local procedure AssertGiftAndOpenAmounts(SalesHeader: Record "Sales Header"; ExpectedGiftAmount: Decimal; ExpectedOpenAmount: Decimal)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        OpenAmount: Decimal;
        GiftAmount: Decimal;
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange("Source Table No.", Database::"G/L Account");
        PaymentLine.CalcSums(Amount);
        GiftAmount := PaymentLine.Amount;
        PaymentLine.SetRange("Source Table No.", Database::"Payment Method");
        PaymentLine.SetRange("Date Captured", 0D);
        PaymentLine.CalcSums(Amount);
        OpenAmount := PaymentLine.Amount;
        _Assert.AreEqual(ExpectedGiftAmount, GiftAmount, 'Only gift captures not already accounted for belong on the order.');
        _Assert.AreEqual(ExpectedOpenAmount, OpenAmount, 'The open authorization must cover the remaining order balance.');
    end;

    [Test]
    procedure DirectImportRejectsWrongStore()
    begin
        // [SCENARIO] A payment import cannot cross stores.
        // [GIVEN] A sales order linked to a Shopify store.
        // [WHEN] Another store requests the payments.
        // [THEN] The error identifies the store mismatch.

        VerifyInvalidImport('OTHER', '{"data":{"order":{"transactions":[]}}}', 'linked to Shopify store');
    end;

    [Test]
    procedure DirectImportRejectsMissingOrder()
    begin
        // [SCENARIO] A missing Shopify order must stop payment import.
        // [GIVEN] A sales order linked to a Shopify store.
        // [WHEN] Shopify returns a null order.
        // [THEN] The import reports missing transactions.

        VerifyInvalidImport(_StoreCodeLbl, '{"data":{"order":null}}', 'did not return transactions');
    end;

    [Test]
    procedure DirectImportRejectsNullTransactions()
    begin
        // [SCENARIO] A null transaction list must stop payment import.
        // [GIVEN] A sales order linked to a Shopify store.
        // [WHEN] Shopify returns null instead of a list of transactions.
        // [THEN] The import reports missing transactions.

        VerifyInvalidImport(_StoreCodeLbl, '{"data":{"order":{"transactions":null}}}', 'did not return transactions');
    end;

    local procedure VerifyInvalidImport(StoreCode: Code[20]; Response: Text; ExpectedError: Text)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        AccountNo: Code[20];
        CapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        GraphQLMock: Codeunit "NPR Spfy Mock GraphQL Client";
    begin
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        LinkShopifyOrder(SalesHeader);
        GraphQLMock.AddResponse('OrderTransactions', Response);
        CapturePayment.SetGraphQLClient(GraphQLMock);
        asserterror CapturePayment.ImportOrderPayments(StoreCode, SalesHeader, AccountNo);
        _Assert.ExpectedError(ExpectedError);
    end;

    [Test]
    procedure DirectImportAcceptsEmptyTransactions()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        CapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        GraphQLMock: Codeunit "NPR Spfy Mock GraphQL Client";
        AccountNo: Code[20];
    begin
        // [SCENARIO] An unpaid Shopify order may have no transactions.

        // [GIVEN] A store linked to an unpaid order.
        CreateGiftOrder(SalesHeader, SalesLine, AccountNo);
        LinkShopifyOrder(SalesHeader);
        GraphQLMock.AddResponse('OrderTransactions', '{"data":{"order":{"transactions":[]}}}');
        CapturePayment.SetGraphQLClient(GraphQLMock);

        // [WHEN] Shopify returns an empty transaction list.
        CapturePayment.ImportOrderPayments(_StoreCodeLbl, SalesHeader, '');

        // [THEN] The import succeeds without adding payment lines.
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        _Assert.IsTrue(PaymentLine.IsEmpty(), 'An unpaid order must not create payments.');
    end;

    local procedure LinkShopifyOrder(SalesHeader: Record "Sales Header")
    var
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
    begin
        AssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Store Code", _StoreCodeLbl, false);
        AssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", TransactionId(97), false);
    end;

    local procedure CreateGiftOrder(var SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line"; var AccountNo: Code[20])
    var
        LibrarySales: Codeunit "Library - Sales";
        LibraryInventory: Codeunit "Library - Inventory";
        LibraryERM: Codeunit "Library - ERM";
    begin
        InitializeDirectGift();
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, LibrarySales.CreateCustomerNo());
        SalesHeader.Validate("Prices Including VAT", true);
        SalesHeader.Modify(true);
        LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, LibraryInventory.CreateItemNo(), 2);
        SalesLine.Validate("Unit Price", 50);
        SalesLine.Modify(true);
        AccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
    end;

    local procedure AssertPaymentDebit(InvoiceNo: Code[20]; AccountNo: Code[20]; ExpectedAmount: Decimal)
    var
        GLEntry: Record "G/L Entry";
    begin
        GLEntry.SetRange("Document Type", GLEntry."Document Type"::Payment);
        GLEntry.SetRange("Document No.", InvoiceNo);
        GLEntry.SetRange("G/L Account No.", AccountNo);
        GLEntry.CalcSums(Amount);
        _Assert.AreEqual(ExpectedAmount, GLEntry.Amount, 'Gift payment posted to the redemption account');
    end;

    local procedure FindGiftPayment(SalesHeader: Record "Sales Header"; AccountNo: Code[20]; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange("Source Table No.", Database::"G/L Account");
        _Assert.AreEqual(1, PaymentLine.Count(), 'One direct gift payment expected.');
        PaymentLine.FindFirst();
        _Assert.AreEqual(AccountNo, PaymentLine."Account No.", 'The payment must use the configured account.');
    end;

    local procedure GiftCaptureJson(Amount: Decimal): Text
    var
        GiftCapture: JsonObject;
        Parent: JsonObject;
        CaptureText: Text;
    begin
        GiftCapture.ReadFrom(GiftCardSaleJson(Amount));
        GiftCapture.Replace('kind', 'CAPTURE');
        Parent.Add('id', 'gid://shopify/OrderTransaction/' + _CapturedAuthorizationTxnId);
        GiftCapture.Add('parentTransaction', Parent);
        GiftCapture.WriteTo(CaptureText);
        exit(CaptureText);
    end;

    local procedure ImportReceivedPayments(SalesHeader: Record "Sales Header"; TransactionsJson: Text; AccountNo: Code[20])
    var
        CapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        GraphQLMock: Codeunit "NPR Spfy Mock GraphQL Client";
    begin
        LinkShopifyOrder(SalesHeader);
        GraphQLMock.AddResponse('OrderTransactions', '{"data":{"order":{"transactions":' + TransactionsJson + '}}}');
        CapturePayment.SetGraphQLClient(GraphQLMock);
        CapturePayment.ImportOrderPayments(_StoreCodeLbl, SalesHeader, AccountNo);
    end;

    local procedure InitializeDirectGift()
    begin
        Initialize();
        _GiftCardId := '2381007';
    end;

    local procedure Initialize()
    var
        Currency: Record Currency;
        Voucher: Record "NPR NpRv Voucher";
        VoucherType: Record "NPR NpRv Voucher Type";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        LcyCode: Code[10];
        VoucherTypeTok: Label 'SPFYPMTGC', Locked = true;
        VoucherNoTok: Label 'SPFYPMTGC01', Locked = true;
        PaymentMethodTok: Label 'SPFYPMT', Locked = true;
    begin
        // Every test gets its own Shopify transaction ids, since the lines earlier tests put on their invoices stay in the database
        // and a transaction's lines on other invoices count against it. The authorization sorts before the gift card, as in production.
        _TestSeed += 1;
        _AuthorizationTxnId := TransactionId(1);
        _GiftCardTxnId := TransactionId(2);
        _GiftCardRefundTxnId := TransactionId(3);
        _CardSaleTxnId := TransactionId(9);
        _CardRefundTxnId := TransactionId(10);
        _CapturedAuthorizationTxnId := TransactionId(5);
        _PointsTxnId := TransactionId(50);

        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        LibrarySpfyVoucher.CreateVoucherType(VoucherTypeTok, _StoreCodeLbl, VoucherType);
        if not Voucher.Get(VoucherNoTok) then
            LibrarySpfyVoucher.CreateVoucher(VoucherNoTok, VoucherType.Code, 'SPFYPMTGCREF01', 300, Voucher);
        _GiftCardId := _GiftCardIdLbl;
        SpfyAssignedIDMgt.AssignShopifyID(Voucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", _GiftCardIdLbl, false);

        // A gift card line cut down to the invoice is rounded in the store currency, which is the local currency here.
        LcyCode := _LibrarySpfyLegacyReturn.Lcy();
        if not Currency.Get(LcyCode) then begin
            Currency.Init();
            Currency.Code := LcyCode;
            Currency."Amount Rounding Precision" := 0.01;
            Currency.Insert();
        end;

        EnsureCardMapping(PaymentMethodTok, _GatewayLbl);
    end;

    local procedure EnsureCardMapping(PaymentMethodCode: Code[10]; Gateway: Text): Code[20]
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
        PaymentMethod: Record "Payment Method";
        LibraryERM: Codeunit "Library - ERM";
        MappingKeyTok: Label '%1_%2', Locked = true;
    begin
        if not PaymentMethod.Get(PaymentMethodCode) then begin
            PaymentMethod.Init();
            PaymentMethod.Code := PaymentMethodCode;
            PaymentMethod.Description := 'Web shop card';
            PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
            PaymentMethod."Bal. Account No." := LibraryERM.CreateGLAccountNoWithDirectPosting();
            PaymentMethod.Insert();
        end;
        if not PaymentMapping.Get('Shopify', LowerCase(StrSubstNo(MappingKeyTok, _StoreCodeLbl, Gateway))) then begin
            PaymentMapping.Init();
            PaymentMapping."External Payment Method Code" := 'Shopify';
            PaymentMapping."External Payment Type" := CopyStr(LowerCase(StrSubstNo(MappingKeyTok, _StoreCodeLbl, Gateway)), 1, MaxStrLen(PaymentMapping."External Payment Type"));
            PaymentMapping."Payment Method Code" := PaymentMethod.Code;
            PaymentMapping.Insert();
        end;
        exit(PaymentMethod."Bal. Account No.");
    end;

    local procedure TransactionId(Offset: Integer): Text[30]
    begin
        exit(Format(238100000 + _TestSeed * 100 + Offset, 0, 9));
    end;

    local procedure InsertInvoice(InvoiceNo: Code[20]; AmountInclVAT: Decimal)
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesInvoiceLine: Record "Sales Invoice Line";
    begin
        SalesInvoiceHeader.Init();
        SalesInvoiceHeader."No." := InvoiceNo;
        SalesInvoiceHeader."Posting Date" := WorkDate();
        SalesInvoiceHeader."NPR External Order No." := InvoiceNo;
        SalesInvoiceHeader.Insert();

        SalesInvoiceLine.Init();
        SalesInvoiceLine."Document No." := InvoiceNo;
        SalesInvoiceLine."Line No." := 10000;
        SalesInvoiceLine.Quantity := 1;
        SalesInvoiceLine.Amount := AmountInclVAT;
        SalesInvoiceLine."Amount Including VAT" := AmountInclVAT;
        SalesInvoiceLine.Insert();
    end;

    local procedure InsertInvoiceForOrder(InvoiceNo: Code[20]; OrderNo: Code[20]; AmountInclVAT: Decimal)
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        InsertInvoice(InvoiceNo, AmountInclVAT);
        SalesInvoiceHeader.Get(InvoiceNo);
        SalesInvoiceHeader."Order No." := OrderNo;
        SalesInvoiceHeader.Modify();
    end;

    /// <summary>
    /// Leaves the line as the payment line rebuild leaves a card line it cut: no amount, the authorized amount kept as requested amount.
    /// </summary>
    local procedure CutToZero(PaymentLine: Record "NPR Magento Payment Line")
    begin
        SetAmount(PaymentLine, 0);
    end;

    local procedure SetAmount(PaymentLine: Record "NPR Magento Payment Line"; NewAmount: Decimal)
    begin
        PaymentLine.Amount := NewAmount;
        PaymentLine."Amount (Store Currency)" := NewAmount;
        PaymentLine.Modify();
    end;

    local procedure InsertOrder(OrderNo: Code[20]; AmountInclVAT: Decimal)
    var
        SalesHeader: Record "Sales Header";
    begin
        InsertSalesDocument(SalesHeader."Document Type"::Order, OrderNo, AmountInclVAT);
    end;

    local procedure InsertSalesDocument(DocumentType: Enum "Sales Document Type"; OrderNo: Code[20]; AmountInclVAT: Decimal)
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
    begin
        SalesHeader.Init();
        SalesHeader."Document Type" := DocumentType;
        SalesHeader."No." := OrderNo;
        SalesHeader."Posting Date" := WorkDate();
        SalesHeader."NPR External Order No." := OrderNo;
        SalesHeader.Insert(false);

        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := OrderNo;
        SalesLine."Line No." := 10000;
        SalesLine.Quantity := 1;
        SalesLine.Amount := AmountInclVAT;
        SalesLine."Amount Including VAT" := AmountInclVAT;
        SalesLine.Insert(false);
    end;

    local procedure AddInvoicePaymentLine(InvoiceNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"; Amount: Decimal; ShopifyTransactionId: Text[30]): Record "NPR Magento Payment Line"
    begin
        exit(AddPaymentLine(Database::"Sales Invoice Header", Enum::"Sales Document Type".FromInteger(0), InvoiceNo, PaymentType, Amount, ShopifyTransactionId));
    end;

    local procedure AddCreditMemoPaymentLine(CreditMemoNo: Code[20]; Amount: Decimal; ShopifyTransactionId: Text[30]): Record "NPR Magento Payment Line"
    begin
        exit(AddPaymentLine(Database::"Sales Cr.Memo Header", Enum::"Sales Document Type".FromInteger(0), CreditMemoNo, Enum::"NPR Magento Payment Type"::"Payment Method", Amount, ShopifyTransactionId));
    end;

    local procedure AddOrderPaymentLine(OrderNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"; Amount: Decimal; ShopifyTransactionId: Text[30]): Record "NPR Magento Payment Line"
    begin
        exit(AddPaymentLine(Database::"Sales Header", Enum::"Sales Document Type"::Order, OrderNo, PaymentType, Amount, ShopifyTransactionId));
    end;

    local procedure AddPaymentLine(DocumentTableNo: Integer; DocumentType: Enum "Sales Document Type"; DocumentNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"; Amount: Decimal; ShopifyTransactionId: Text[30]) PaymentLine: Record "NPR Magento Payment Line"
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        LineNo: Integer;
    begin
        PaymentLine.SetRange("Document Table No.", DocumentTableNo);
        PaymentLine.SetRange("Document Type", DocumentType);
        PaymentLine.SetRange("Document No.", DocumentNo);
        if PaymentLine.FindLast() then
            LineNo := PaymentLine."Line No.";
        PaymentLine.Init();
        PaymentLine."Document Table No." := DocumentTableNo;
        PaymentLine."Document Type" := DocumentType;
        PaymentLine."Document No." := DocumentNo;
        PaymentLine."Line No." := LineNo + 10000;
        PaymentLine."Payment Type" := PaymentType;
        PaymentLine."No." := ShopifyTransactionId;
        PaymentLine.Amount := Amount;
        PaymentLine."Requested Amount" := Amount;
        PaymentLine."Amount (Store Currency)" := Amount;
        PaymentLine."Requested Amt. (Store Curr.)" := Amount;
        PaymentLine.Insert();
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyTransactionId, false);
    end;

    /// <summary>
    /// Reserves the voucher for the voucher line, as the order import does when it adds the gift card's payment line.
    /// </summary>
    local procedure AddOrderVoucherReservation(PaymentLine: Record "NPR Magento Payment Line")
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Voucher: Record "NPR NpRv Voucher";
        VoucherNoTok: Label 'SPFYPMTGC01', Locked = true;
    begin
        Voucher.Get(VoucherNoTok);
        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Payment Line";
        NpRvSalesLine."Document Type" := PaymentLine."Document Type";
        NpRvSalesLine."Document No." := PaymentLine."Document No.";
        NpRvSalesLine."Document Line No." := PaymentLine."Line No.";
        NpRvSalesLine.Type := NpRvSalesLine.Type::Payment;
        NpRvSalesLine."Voucher Type" := Voucher."Voucher Type";
        NpRvSalesLine."Voucher No." := Voucher."No.";
        NpRvSalesLine."Reference No." := Voucher."Reference No.";
        NpRvSalesLine.Amount := PaymentLine.Amount;
        NpRvSalesLine."Reservation Line Id" := PaymentLine.SystemId;
        NpRvSalesLine.Insert();
    end;

    local procedure OrderVoucherReservation(OrderNo: Code[20]): Decimal
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
    begin
        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Payment Line");
        NpRvSalesLine.SetRange("Document Type", NpRvSalesLine."Document Type"::Order);
        NpRvSalesLine.SetRange("Document No.", OrderNo);
        NpRvSalesLine.SetRange(Type, NpRvSalesLine.Type::Payment);
        NpRvSalesLine.CalcSums(Amount);
        exit(NpRvSalesLine.Amount);
    end;

    local procedure MarkPosted(PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.Posted := true;
        PaymentLine.Modify();
    end;

    /// <summary>
    /// Marks the line captured by BC; for a voucher line that means the voucher was redeemed for it at capture.
    /// </summary>
    local procedure MarkCaptured(PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine."Date Captured" := WorkDate();
        PaymentLine.Modify();
    end;

    local procedure LineAmount(PaymentLine: Record "NPR Magento Payment Line"): Decimal
    begin
        PaymentLine.Find();
        exit(PaymentLine.Amount);
    end;

    local procedure InvoiceRecordId(InvoiceNo: Code[20]): RecordId
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.Get(InvoiceNo);
        exit(SalesInvoiceHeader.RecordId());
    end;

    local procedure OrderRecordId(OrderNo: Code[20]): RecordId
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, OrderNo);
        exit(SalesHeader.RecordId());
    end;

    /// <summary>
    /// Runs the payment line rebuild of a sales order or posted invoice on the NC task queue or on the Shopify Task List.
    /// </summary>
    local procedure UpdatePaymentLines(TaskList: Boolean; DocumentRecordId: RecordId; TransactionsJson: Text)
    var
        NcTask: Record "NPR Nc Task";
        SpfyTask: Record "NPR Spfy Task";
        TempSpfyTransactionBuffer: Record "NPR Spfy Transaction Buffer" temporary;
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        SpfyTaskCapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        Transactions: JsonArray;
        Transaction: JsonToken;
    begin
        Transactions.ReadFrom(TransactionsJson);
        if TaskList then begin
            SpfyTask."Record ID" := DocumentRecordId;
            SpfyTask."Store Code" := CopyStr(_StoreCodeLbl, 1, MaxStrLen(SpfyTask."Store Code"));
            foreach Transaction in Transactions do
                SpfyTaskCapturePayment.ProcessTransaction(Transaction, SpfyTask, TempSpfyTransactionBuffer);
            SpfyTaskCapturePayment.UpdatePmtLines(SpfyTask, Transactions, TempSpfyTransactionBuffer);
        end else begin
            NcTask."Record ID" := DocumentRecordId;
            NcTask."Store Code" := CopyStr(_StoreCodeLbl, 1, MaxStrLen(NcTask."Store Code"));
            foreach Transaction in Transactions do
                SpfyCapturePayment.ProcessTransaction(Transaction, NcTask, TempSpfyTransactionBuffer);
            SpfyCapturePayment.UpdatePmtLines(NcTask, Transactions, TempSpfyTransactionBuffer);
        end;
    end;

    /// <summary>
    /// The order's transactions: a card authorization, whose id sorts first, and a gift card sale.
    /// </summary>
    local procedure CardAndGiftCardJson(AuthorizedAmount: Decimal; GiftCardAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(AuthorizedAmount), GiftCardSaleJson(GiftCardAmount)));
    end;

    /// <summary>
    /// An authorization Shopify still holds open, whose id sorts first, and a later one Shopify reports as fully captured.
    /// </summary>
    local procedure OpenAndCapturedAuthorizationsJson(OpenAmount: Decimal; CapturedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(_AuthorizationTxnId, OpenAmount, OpenAmount), AuthorizationJson(_CapturedAuthorizationTxnId, CapturedAmount, 0), CaptureJson(TransactionId(12), _CapturedAuthorizationTxnId, CapturedAmount)));
    end;

    local procedure PartlyCapturedCardJson(AuthorizedAmount: Decimal; UnsettledAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(AuthorizedAmount, UnsettledAmount)));
    end;

    local procedure CapturedCardAndGiftCardJson(AuthorizedAmount: Decimal; GiftCardAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(AuthorizedAmount, 0), CaptureJson(TransactionId(11), _AuthorizationTxnId, AuthorizedAmount), GiftCardSaleJson(GiftCardAmount)));
    end;

    local procedure FinallyCapturedAuthorizationJson(AuthorizedAmount: Decimal; CapturedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(AuthorizedAmount, 0), CaptureJson(TransactionId(13), _AuthorizationTxnId, CapturedAmount)));
    end;

    local procedure OpenAndVoidedAuthorizationsJson(OpenAmount: Decimal; VoidedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(_AuthorizationTxnId, OpenAmount, OpenAmount), AuthorizationJson(TransactionId(6), VoidedAmount, 0)));
    end;

    local procedure TwoOpenAuthorizationsJson(FirstAmount: Decimal; SecondAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(_AuthorizationTxnId, FirstAmount, FirstAmount), AuthorizationJson(TransactionId(7), SecondAmount, SecondAmount)));
    end;

    local procedure ThreeOpenAuthorizationsJson(Amount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(_AuthorizationTxnId, Amount, Amount), AuthorizationJson(TransactionId(7), Amount, Amount), AuthorizationJson(TransactionId(8), Amount, Amount)));
    end;

    local procedure CaptureJson(CaptureTxnId: Text; ParentTxnId: Text; Amount: Decimal): Text
    var
        CaptureTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"CAPTURE","status":"SUCCESS","gateway":"%5","processedAt":"2026-10-09T08:00:00Z","parentTransaction":{"id":"gid://shopify/OrderTransaction/%2","kind":"AUTHORIZATION"},"amountSet":{"presentmentMoney":{"amount":"%3","currencyCode":"%4"},"shopMoney":{"amount":"%3","currencyCode":"%4"}},"receiptJson":"{}"}', Locked = true;
    begin
        exit(StrSubstNo(CaptureTok, CaptureTxnId, ParentTxnId, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy(), _GatewayLbl));
    end;

    local procedure GiftCardAndCardSaleJson(GiftCardAmount: Decimal; CardSaleAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, GiftCardSaleJson(GiftCardAmount), CardSaleJson(CardSaleAmount)));
    end;

    local procedure RefundedGiftCardJson(AuthorizedAmount: Decimal; GiftCardAmount: Decimal; RefundedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, AuthorizationJson(AuthorizedAmount), GiftCardSaleJson(GiftCardAmount), RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', RefundedAmount)));
    end;

    local procedure PartlyRefundedGiftCardJson(GiftCardAmount: Decimal; RefundedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, GiftCardSaleJson(GiftCardAmount), RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', RefundedAmount)));
    end;

    /// <summary>
    /// An authorization Shopify captured in full, and a refund of that capture, which Shopify parents to the capture.
    /// </summary>
    local procedure RefundedCaptureJson(AuthorizedAmount: Decimal; RefundedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok,
            AuthorizationJson(AuthorizedAmount, 0), CaptureJson(TransactionId(14), _AuthorizationTxnId, AuthorizedAmount),
            RefundJson(_CardRefundTxnId, TransactionId(14), _GatewayLbl, RefundedAmount)));
    end;

    /// <summary>
    /// An authorization Shopify still holds partly open, a capture of part of it, a refund of that capture, which Shopify parents to the capture, and a gift card sale.
    /// </summary>
    local procedure PartlyCapturedRefundedCardAndGiftCardJson(AuthorizedAmount: Decimal; UnsettledAmount: Decimal; CapturedAmount: Decimal; RefundedAmount: Decimal; GiftCardAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3,%4]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok,
            AuthorizationJson(AuthorizedAmount, UnsettledAmount), CaptureJson(TransactionId(15), _AuthorizationTxnId, CapturedAmount),
            RefundJson(_CardRefundTxnId, TransactionId(15), _GatewayLbl, RefundedAmount), GiftCardSaleJson(GiftCardAmount)));
    end;

    /// <summary>
    /// An authorization Shopify still holds partly open, a capture of part of it, and a refund of that capture.
    /// </summary>
    local procedure PartlyCapturedRefundedJson(AuthorizedAmount: Decimal; UnsettledAmount: Decimal; CaptureTxnId: Text; CapturedAmount: Decimal; RefundedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok,
            AuthorizationJson(AuthorizedAmount, UnsettledAmount), CaptureJson(CaptureTxnId, _AuthorizationTxnId, CapturedAmount),
            RefundJson(_CardRefundTxnId, CaptureTxnId, _GatewayLbl, RefundedAmount)));
    end;

    /// <summary>
    /// A gift card sale with two refunds: the gift card refund transaction a credit memo books in the test, and another one.
    /// </summary>
    local procedure GiftCardWithBookedAndOpenRefundJson(GiftCardAmount: Decimal; BookedRefundAmount: Decimal; OpenRefundTxnId: Text; OpenRefundAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, GiftCardSaleJson(GiftCardAmount),
            RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', BookedRefundAmount), RefundJson(OpenRefundTxnId, _GiftCardTxnId, 'gift_card', OpenRefundAmount)));
    end;

    /// <summary>
    /// An authorization Shopify captured in full in two captures, a refund of the first capture (the card refund transaction a credit memo books in the test)
    /// and a refund of the second.
    /// </summary>
    local procedure TwoCapturesWithBookedAndOpenRefundJson(FirstCaptureTxnId: Text; FirstCaptureAmount: Decimal; SecondCaptureTxnId: Text; SecondCaptureAmount: Decimal; BookedRefundAmount: Decimal; OpenRefundTxnId: Text; OpenRefundAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3,%4,%5]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok,
            AuthorizationJson(FirstCaptureAmount + SecondCaptureAmount, 0),
            CaptureJson(FirstCaptureTxnId, _AuthorizationTxnId, FirstCaptureAmount), CaptureJson(SecondCaptureTxnId, _AuthorizationTxnId, SecondCaptureAmount),
            RefundJson(_CardRefundTxnId, FirstCaptureTxnId, _GatewayLbl, BookedRefundAmount), RefundJson(OpenRefundTxnId, SecondCaptureTxnId, _GatewayLbl, OpenRefundAmount)));
    end;

    local procedure FullyRefundedCardSaleAndPartlyRefundedGiftCardJson(CardSaleAmount: Decimal; GiftCardAmount: Decimal; GiftCardRefundedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3,%4]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok,
            CardSaleJson(CardSaleAmount), RefundJson(_CardRefundTxnId, _CardSaleTxnId, _GatewayLbl, CardSaleAmount),
            GiftCardSaleJson(GiftCardAmount), RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', GiftCardRefundedAmount)));
    end;

    /// <summary>
    /// Shopify's order as the Ecommerce import reads it, with no line items, fulfillments or shipping lines and the given transactions.
    /// </summary>
    local procedure OrderResponseJson(TransactionsJson: Text): JsonToken
    var
        Response: JsonToken;
        OrderTok: Label '{"data":{"order":{"lineItems":[],"fulfillments":[],"shippingLines":[],"transactions":%1}}}', Locked = true;
    begin
        Response.ReadFrom(StrSubstNo(OrderTok, TransactionsJson));
        exit(Response);
    end;

    local procedure OrderHeader(OrderNo: Code[20]): Record "Sales Header"
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, OrderNo);
        exit(SalesHeader);
    end;

    local procedure PartlyRefundedCardSaleJson(CardSaleAmount: Decimal; RefundedAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, CardSaleJson(CardSaleAmount), RefundJson(_CardRefundTxnId, _CardSaleTxnId, _GatewayLbl, RefundedAmount)));
    end;

    local procedure GiftCardOnlyJson(GiftCardAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, GiftCardSaleJson(GiftCardAmount)));
    end;

    local procedure FullyRefundedGiftCardJson(GiftCardAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, GiftCardSaleJson(GiftCardAmount), RefundJson(_GiftCardRefundTxnId, _GiftCardTxnId, 'gift_card', GiftCardAmount)));
    end;

    local procedure GiftCardAndRefundedCardSaleJson(GiftCardAmount: Decimal; CardSaleAmount: Decimal): Text
    var
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        exit(StrSubstNo(TransactionsTok, GiftCardSaleJson(GiftCardAmount), CardSaleJson(CardSaleAmount), RefundJson(_CardRefundTxnId, _CardSaleTxnId, _GatewayLbl, CardSaleAmount)));
    end;

    local procedure AuthorizationJson(Amount: Decimal): Text
    begin
        exit(AuthorizationJson(Amount, Amount));
    end;

    local procedure AuthorizationJson(Amount: Decimal; UnsettledAmount: Decimal): Text
    begin
        exit(AuthorizationJson(_AuthorizationTxnId, Amount, UnsettledAmount));
    end;

    local procedure AuthorizationJson(TxnId: Text; Amount: Decimal; UnsettledAmount: Decimal): Text
    var
        AuthorizationTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"AUTHORIZATION","status":"SUCCESS","gateway":"%2","paymentId":"pay-%1","processedAt":"2026-10-08T13:39:20Z","amountSet":{"presentmentMoney":{"amount":"%3","currencyCode":"%4"},"shopMoney":{"amount":"%3","currencyCode":"%4"}},"totalUnsettledSet":{"presentmentMoney":{"amount":"%5","currencyCode":"%4"},"shopMoney":{"amount":"%5","currencyCode":"%4"}},"receiptJson":"{}"}', Locked = true;
    begin
        exit(StrSubstNo(AuthorizationTok, TxnId, _GatewayLbl, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy(), Format(UnsettledAmount, 0, 9)));
    end;

    local procedure GiftCardSaleJson(Amount: Decimal): Text
    var
        GiftCardSaleTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"SALE","status":"SUCCESS","gateway":"gift_card","processedAt":"2026-10-08T13:39:19Z","amountSet":{"presentmentMoney":{"amount":"%2","currencyCode":"%3"},"shopMoney":{"amount":"%2","currencyCode":"%3"}},"receiptJson":"{\"gift_card_id\":\"gid://shopify/GiftCard/%4\"}"}', Locked = true;
    begin
        exit(StrSubstNo(GiftCardSaleTok, _GiftCardTxnId, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy(), _GiftCardId));
    end;

    local procedure CardSaleJson(Amount: Decimal): Text
    begin
        exit(CardSaleJson(Amount, _CardSaleTxnId, _GatewayLbl));
    end;

    local procedure CardSaleJson(Amount: Decimal; TxnId: Text[30]; Gateway: Text): Text
    var
        CardSaleTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"SALE","status":"SUCCESS","gateway":"%2","paymentId":"pay-%1","processedAt":"2026-10-08T13:39:21Z","amountSet":{"presentmentMoney":{"amount":"%3","currencyCode":"%4"},"shopMoney":{"amount":"%3","currencyCode":"%4"}},"receiptJson":"{}"}', Locked = true;
    begin
        exit(StrSubstNo(CardSaleTok, TxnId, Gateway, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy()));
    end;

    local procedure RefundJson(RefundTxnId: Text; ParentTxnId: Text; Gateway: Text; Amount: Decimal): Text
    var
        RefundTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"REFUND","status":"SUCCESS","gateway":"%5","processedAt":"2026-10-09T09:00:00Z","parentTransaction":{"id":"gid://shopify/OrderTransaction/%2","kind":"SALE"},"amountSet":{"presentmentMoney":{"amount":"%3","currencyCode":"%4"},"shopMoney":{"amount":"%3","currencyCode":"%4"}},"receiptJson":"{}"}', Locked = true;
    begin
        exit(StrSubstNo(RefundTok, RefundTxnId, ParentTxnId, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy(), Gateway));
    end;

    local procedure InvoiceLineCount(InvoiceNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Integer
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        exit(PaymentLine.Count());
    end;

    local procedure InvoiceLinesAmount(InvoiceNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        PaymentLine.CalcSums(Amount);
        exit(PaymentLine.Amount);
    end;

    local procedure InvoiceLinesTotal(InvoiceNo: Code[20]): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.CalcSums(Amount);
        exit(PaymentLine.Amount);
    end;

    local procedure OrderLinesAmount(OrderNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", OrderNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        PaymentLine.CalcSums(Amount);
        exit(PaymentLine.Amount);
    end;

    local procedure OrderLinesRequestedAmount(OrderNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", OrderNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        PaymentLine.CalcSums("Requested Amount");
        exit(PaymentLine."Requested Amount");
    end;

    local procedure OrderLinesRequestedStoreCurrencyAmount(OrderNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", OrderNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        PaymentLine.CalcSums("Requested Amt. (Store Curr.)");
        exit(PaymentLine."Requested Amt. (Store Curr.)");
    end;

    local procedure OrderCardLine(OrderNo: Code[20]; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", OrderNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.FindFirst();
    end;

    local procedure OrderLinesStoreCurrencyAmount(OrderNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", OrderNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        PaymentLine.CalcSums("Amount (Store Currency)");
        exit(PaymentLine."Amount (Store Currency)");
    end;

    local procedure InvoiceLineAmountForTransaction(InvoiceNo: Code[20]; ShopifyTransactionId: Text[30]): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("No.", ShopifyTransactionId);
        PaymentLine.CalcSums(Amount);
        exit(PaymentLine.Amount);
    end;

    local procedure CardRequestedAmount(InvoiceNo: Code[20]): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.FindFirst();
        exit(PaymentLine."Requested Amount");
    end;
}
#endif
