codeunit 85614 "NPR Ecom Posting Channel Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _LibPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _TestIntegration: Codeunit "NPR PG CI Test Integration";
        _EcomSentrySubs: Codeunit "NPR Library Ecom Sentry Subs";

    [Test]
    procedure BatchFailureDoesNotStopNextOrder()
    var
        EcomSalesHeaderA: Record "NPR Ecom Sales Header";
        EcomSalesHeaderB: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        BatchRan: Boolean;
    begin
        // [Scenario] Recording order A's failure inside the batch must not stop the batch: order B after it is
        //            still posted.
        Initialize(Subs);

        // [Given] order A fails on its posting date, order B is good and comes after A
        CreateConvertedVoucherOrder(EcomSalesHeaderA, Subs);
        CreateConvertedVoucherOrder(EcomSalesHeaderB, Subs);
        MoveSalesDocPostingDateOutOfRange(EcomSalesHeaderA);

        // [When] both are batch posted
        BatchRan := RunBatchPost(EcomSalesHeaderA."Created Doc No." + '|' + EcomSalesHeaderB."Created Doc No.");

        // [Then] the batch completes, A has its error recorded and B is invoiced
        EcomSalesHeaderA.Get(EcomSalesHeaderA."Entry No.");
        EcomSalesHeaderB.Get(EcomSalesHeaderB."Entry No.");
        _Assert.IsTrue(BatchRan, StrSubstNo('The batch run should complete, last error: %1', GetLastErrorText()));
        _Assert.IsTrue(EcomSalesHeaderA."Last Posting Error Message".Contains(SalesHeader.FieldCaption("Posting Date")),
            StrSubstNo('A: The posting error should name the posting date, got: %1', EcomSalesHeaderA."Last Posting Error Message"));
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeaderB), 'B: posted invoices');
        _Assert.AreEqual('', EcomSalesHeaderB."Last Posting Error Message", 'B: Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure TempBatchPostKeepsRecordedError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        TempSalesHeader: Record "Sales Header" temporary;
        TempErrorMessage: Record "Error Message" temporary;
        BatchProcessingMgt: Codeunit "Batch Processing Mgt.";
        ErrorMessageMgt: Codeunit "Error Message Management";
        ErrorMessageHandler: Codeunit "Error Message Handler";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        SalesHeaderRef: RecordRef;
        MissingCustomerReported: Boolean;
    begin
        // [Scenario] A temporary sales order fails batch posting without replacing its linked ecom order's stored error.

        // [Given] A recorded ecom posting error and a linked temporary sales order without a sell-to customer.
        InsertTempSalesOrderWithRecordedError(TempSalesHeader, EcomSalesHeader);
        Subs.SetSuppressErrorUi();
        BindSubscription(Subs);
        ErrorMessageMgt.Activate(ErrorMessageHandler);
        SalesHeaderRef.GetTable(TempSalesHeader);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::Invoice, true);
        BatchProcessingMgt.SetProcessingCodeunit(Codeunit::"Sales-Post");

        // [When] The temporary order is batch posted.
        BatchProcessingMgt.BatchProcess(SalesHeaderRef);

        // [Then] The batch reports the missing customer and preserves the stored ecom error.
        BatchProcessingMgt.GetErrorMessages(TempErrorMessage);
        if TempErrorMessage.FindSet() then
            repeat
                MissingCustomerReported := TempErrorMessage.Message.Contains(TempSalesHeader.FieldCaption("Sell-to Customer No."));
            until MissingCustomerReported or (TempErrorMessage.Next() = 0);
        _Assert.IsTrue(MissingCustomerReported, 'Batch posting must report the missing sell-to customer');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('A recorded posting error', EcomSalesHeader."Last Posting Error Message", 'Temporary batch posting must preserve the stored posting error');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure BatchPostCancelledWithoutErrorKeepsRecordedError()
    var
        EcomSalesHeaderA: Record "NPR Ecom Sales Header";
        EcomSalesHeaderB: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        BatchRan: Boolean;
    begin
        // [Scenario] Sales-Post raises Error('') when the user answers No to one of its confirms during a batch post.
        //            Nothing is posted for that order, so the error recorded by an earlier failed post stays.
        Initialize(Subs);

        // [Given] order A with a recorded posting error whose post stops with Error('') before posting, and a good order B
        CreateConvertedVoucherOrder(EcomSalesHeaderA, Subs);
        SetRecordedPostingError(EcomSalesHeaderA);
        Subs.FailBeforePost(EcomSalesHeaderA.SystemId, '');
        CreateConvertedVoucherOrder(EcomSalesHeaderB, Subs);

        // [When] both are batch posted
        BatchRan := RunBatchPost(EcomSalesHeaderA."Created Doc No." + '|' + EcomSalesHeaderB."Created Doc No.");

        // [Then] A is not posted and keeps its recorded error, and B is invoiced
        EcomSalesHeaderA.Get(EcomSalesHeaderA."Entry No.");
        _Assert.IsTrue(BatchRan, StrSubstNo('The batch run should complete, last error: %1', GetLastErrorText()));
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeaderA), 'A: posted invoices');
        _Assert.AreEqual('A recorded posting error', EcomSalesHeaderA."Last Posting Error Message", 'A: Last Posting Error Message');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeaderB), 'B: posted invoices');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure JobQueueEmptyErrorAfterEarlierPartialPostRecordsFailure()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        EmptyPostingErrorTxt: Label 'Posting failed without an error message.', Locked = true;
    begin
        // [Scenario] Codeunit 88 posts part of an order. A later codeunit 88 post of the same order, in the same session,
        //            fails with Error('') before posting. The failure is judged against the invoices that exist before that
        //            post, so it is recorded as a failed post, not taken for a cancel or a failure after posting.
        Initialize(Subs);

        // [Given] a converted order with a voucher line and an item line, where codeunit 88 posts only the voucher line
        InsertVoucherAndItemOrder(EcomSalesHeader, Subs);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomCreateVoucherJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        DoNotShipItemLines(EcomSalesHeader);
        RunPostViaJobQueue(EcomSalesHeader);
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Fixture: posted invoices');

        // [When] codeunit 88 posts it again and the post stops with Error('') before posting
        Subs.FailBeforePost(EcomSalesHeader.SystemId, '');
        asserterror RunPostViaJobQueue(EcomSalesHeader);
        _Assert.AreEqual('', GetLastErrorText(), 'The job queue retry should raise the original empty posting error');

        // [Then] no further invoice was posted and the empty failure is recorded as a failed post
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(EmptyPostingErrorTxt, EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure JobQueueEmptyErrorWithRejectedWriteKeepsOriginalError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] Saving the fallback for an empty posting error also fails. The job queue must retain its original empty error.
        Initialize(Subs);

        // [Given] an order whose posting raises Error('') and whose fallback error cannot be written
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        Subs.FailBeforePost(EcomSalesHeader.SystemId, '');
        Subs.RejectPostingErrorWrite(EcomSalesHeader.SystemId);

        _EcomSentrySubs.SetFailBeforeSend(true);

        // [When] codeunit 88 posts it and fails, and the warning subscriber fails too
        asserterror RunPostViaJobQueue(EcomSalesHeader);

        // [Then] the writer was reached and one warning about it was attempted, but its error does not replace the
        //        empty posting error
        _Assert.AreEqual('', GetLastErrorText(), 'The rejected write must not replace the empty posting error');
        _Assert.AreEqual(1, Subs.GetPostCalls(), 'Posting attempts');
        _Assert.AreEqual(1, Subs.GetPostingErrorWrites(), 'The hook should attempt to write the posting error');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('persist_failed'), 'Writer failure warnings');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure PartialInvoiceFailingAfterPostSalesDocKeepsStatusWithoutSecondUpdate()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] The automatic post invoices part of an order and the Partially Invoiced status is committed with it;
        //            then OnAfterPostSalesDoc fails. The status already follows the invoice, so it is not updated again.
        Initialize(Subs);

        // [Given] an order with a voucher line and an item line whose automatic post fails in OnAfterPostSalesDoc
        InsertVoucherAndItemOrder(EcomSalesHeader, Subs);
        Subs.FailAfterPostSalesDoc(EcomSalesHeader.SystemId);

        // [When] the order job converts it and posts the voucher line
        AutoPostVoucherAndItemOrder(EcomSalesHeader, Subs);

        // [Then] it is Partially Invoiced with one invoice, the failure is recorded, and the status was updated once
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::"Partially Invoiced", EcomSalesHeader."Posting Status", 'Posting Status');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Subs.MarkerAfterPostSalesDoc()),
            StrSubstNo('The message should carry the follow-up error, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.AreEqual(1, Subs.GetStatusRefreshCalls(), 'Posting Status updates');
        UnbindSubscription(Subs);
    end;

#if not (BC27 or BC28)
    [Test]
    procedure TempInteractivePostKeepsRecordedError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        TempSalesHeader: Record "Sales Header" temporary;
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Posted: Boolean;
    begin
        // [Scenario] A temporary sales order fails interactive posting without replacing its linked ecom order's stored error.

        // [Given] A recorded ecom posting error and a linked temporary sales order without a sell-to customer.
        InsertTempSalesOrderWithRecordedError(TempSalesHeader, EcomSalesHeader);
        Subs.SetSuppressErrorUi();
        BindSubscription(Subs);

        // [When] The temporary order is sent to posting.
        Posted := TempSalesHeader.SendToPosting(Codeunit::"Sales-Post");

        // [Then] Posting reports the missing customer and preserves the stored ecom error.
        _Assert.IsFalse(Posted, 'Temporary order posting must fail');
        _Assert.IsTrue(Subs.GetShownErrors().Contains(TempSalesHeader.FieldCaption("Sell-to Customer No.")), 'Posting must report the missing sell-to customer');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('A recorded posting error', EcomSalesHeader."Last Posting Error Message", 'Temporary interactive posting must preserve the stored posting error');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure HandledPostThenFailedBatchReleaseRecordsNothing()
    var
        EcomSalesHeaderA: Record "NPR Ecom Sales Header";
        EcomSalesHeaderB: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] A subscriber handles the Post action, so the post never runs and the count the hooks took before it
        //            is never used. A later Release of several orders that fails on that order records nothing.
        Initialize(Subs);

        // [Given] two converted ecom orders; a subscriber handles the Post action of A, and the release of A fails
        CreateConvertedVoucherOrder(EcomSalesHeaderA, Subs);
        CreateConvertedVoucherOrder(EcomSalesHeaderB, Subs);
        Subs.SetHandleSendToPosting(true);
        SendToPosting(EcomSalesHeaderA);
        Subs.SetHandleSendToPosting(false);
        Subs.FailManualRelease(EcomSalesHeaderA.SystemId);

        // [When] both are released in one batch
        RunBatchRelease(EcomSalesHeaderA."Created Doc No." + '|' + EcomSalesHeaderB."Created Doc No.");

        // [Then] the release of A failed and nothing is recorded on it
        EcomSalesHeaderA.Get(EcomSalesHeaderA."Entry No.");
        _Assert.AreEqual(1, Subs.GetReleaseFailures(), 'Failed releases of A');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeaderA), 'Posted invoices');
        _Assert.AreEqual('', EcomSalesHeaderA."Last Posting Error Message", 'A: Last Posting Error Message');
        UnbindSubscription(Subs);
    end;
#endif

    [Test]
    procedure FollowUpMessageNamesTheInvoiceOfThisPost()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
    begin
        // [Scenario] An order has an invoice already, and its next invoice gets a number that sorts before the first
        //            one. When a step after that post fails, the message names the invoice this post created.
        Initialize(Subs);

        // [Given] a Partially Invoiced order with one invoice, whose next invoice number sorts before it, and whose
        //         final post fails in OnAfterFinalizePosting
        CreatePartiallyInvoicedOrder(EcomSalesHeader, Subs);
        FirstInvoiceNo := FindInvoiceNo(EcomSalesHeader);
        SecondInvoiceNo := CopyStr('0' + Format(10000 + Random(89999), 0, 9), 1, MaxStrLen(SecondInvoiceNo));
        _Assert.IsTrue(SecondInvoiceNo < FirstInvoiceNo, StrSubstNo('Fixture: %1 should sort before %2', SecondInvoiceNo, FirstInvoiceNo));
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader."Posting No." := SecondInvoiceNo;
        SalesHeader.Modify();
        Commit();
        Subs.FailAfterFinalize(EcomSalesHeader.SystemId);

        // [When] the rest of it is batch posted
        RunBatchPost(EcomSalesHeader."Created Doc No.");

        // [Then] the message names the second invoice, not the first
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(2, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(SecondInvoiceNo),
            StrSubstNo('The message should name invoice %1, got: %2', SecondInvoiceNo, EcomSalesHeader."Last Posting Error Message"));
        _Assert.IsFalse(EcomSalesHeader."Last Posting Error Message".Contains(FirstInvoiceNo),
            StrSubstNo('The message should not name the earlier invoice %1, got: %2', FirstInvoiceNo, EcomSalesHeader."Last Posting Error Message"));
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure JobQueueRejectedRecordWriteRaisesPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        RaisedError: Text;
    begin
        // [Scenario] Post via Job Queue fails and recording the posting error fails too. Codeunit 88 still raises
        //            the posting error, not the error of the failed write.
        Initialize(Subs);

        // [Given] a converted ecom order whose posting date is outside the allowed range and whose posting error
        //         cannot be written
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        MoveSalesDocPostingDateOutOfRange(EcomSalesHeader);
        Subs.RejectPostingErrorWrite(EcomSalesHeader.SystemId);

        // [When] codeunit 88 posts it and fails
        asserterror RunPostViaJobQueue(EcomSalesHeader);
        RaisedError := GetLastErrorText();

        // [Then] the raised error is the posting error, the write was attempted, and nothing is stored
        _Assert.IsTrue(RaisedError.Contains(SalesHeader.FieldCaption("Posting Date")),
            StrSubstNo('Codeunit 88 should raise the posting error, got: %1', RaisedError));
        _Assert.IsFalse(RaisedError.Contains(Subs.MarkerRejectedWrite()),
            StrSubstNo('Codeunit 88 should not raise the write error, got: %1', RaisedError));
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        _Assert.AreEqual(1, Subs.GetPostingErrorWrites(), 'The hook should attempt to write the posting error');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure JobQueueFollowUpFailureWithBatchResetHandledRecordsAfterPost()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] Post via Job Queue invoices the order and a step after finalizing fails, while a subscriber handles
        //            OnBeforeBatchProcessingErrorReset and so removes the commit codeunit 88 would otherwise make. The
        //            follow-up failure is still recorded, because the record does not depend on that commit.
        Initialize(Subs);

        // [Given] an order whose posting fails in OnAfterFinalizePosting, and the batch error reset handled
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        Subs.FailAfterFinalize(EcomSalesHeader.SystemId);
        Subs.SetHandleBatchErrorReset();

        // [When] codeunit 88 posts it
        asserterror RunPostViaJobQueue(EcomSalesHeader);
        _Assert.ExpectedError(Subs.MarkerAfterFinalize());

        // [Then] the follow-up failure is still recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        AssertFollowUpRecorded(EcomSalesHeader, Subs.MarkerAfterFinalize());
        UnbindSubscription(Subs);
    end;

#if not (BC27 or BC28)
    [Test]
    procedure InteractivePostFailureRecordsPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Posted: Boolean;
    begin
        // [Scenario] A user posts an ecom sales order and the post fails on the posting date. The error is recorded.
        Initialize(Subs);

        // [Given] a converted ecom order whose sales order has a posting date outside the allowed range
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        MoveSalesDocPostingDateOutOfRange(EcomSalesHeader);

        // [When] it is posted the way the Post action does
        Posted := SendToPosting(EcomSalesHeader);

        // [Then] the post failed and the error is recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.IsFalse(Posted, 'SendToPosting result');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(SalesHeader.FieldCaption("Posting Date")),
            StrSubstNo('The posting error should name the posting date, got: %1', EcomSalesHeader."Last Posting Error Message"));
        UnbindSubscription(Subs);
    end;

    [Test]
    [HandlerFunctions('ShipAndInvoiceSelection')]
    procedure InteractivePostThroughDialogPlainErrorRecordsPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Marker: Text;
        Posted: Boolean;
    begin
        // [Scenario] A user posts through Sales-Post (Yes/No), selects Ship and Invoice, and the post fails with a
        //            plain Error that Error Message Management has not logged. The post was tried, so the error is
        //            recorded.
        Initialize(Subs);

        // [Given] a converted ecom order and a subscriber that raises a plain error before posting
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        Marker := 'MARKER-K plain error before posting';
        Subs.FailBeforePost(EcomSalesHeader.SystemId, Marker);

        // [When] it is posted through Sales-Post (Yes/No) with Ship and Invoice selected
        Posted := SendToPostingWithDialog(EcomSalesHeader);

        // [Then] the post failed and the plain error is recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.IsFalse(Posted, 'SendToPosting result');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Marker),
            StrSubstNo('The plain error should be recorded, got: %1', EcomSalesHeader."Last Posting Error Message"));
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure InteractivePostCancelledWithoutErrorKeepsRecordedError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] Sales-Post raises Error('') when the user answers No to one of its confirms. Nothing is posted,
        //            so the error recorded by an earlier failed post stays and is not replaced.
        Initialize(Subs);

        // [Given] a converted ecom order with a recorded posting error, and a post that stops with Error('') before posting
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        SetRecordedPostingError(EcomSalesHeader);
        Subs.FailBeforePost(EcomSalesHeader.SystemId, '');

        // [When] it is posted the way the Post action does
        asserterror SendToPosting(EcomSalesHeader);

        // [Then] the post ends silently as a cancel does, nothing was posted, and the recorded error is unchanged
        _Assert.AreEqual('', GetLastErrorText(), 'The cancelled post must stay silent');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual('A recorded posting error', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure InteractivePostFailingSilentlyAfterPostingRecordsAfterPost()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] An interactive post commits the invoice, and a later step then stops with Error(''). Unlike a
        //            cancelled post, an invoice was posted, so the failure after posting is recorded.
        Initialize(Subs);

        // [Given] a converted ecom order whose post stops with Error('') after the invoice was committed
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        Subs.FailAfterFinalizeSilently(EcomSalesHeader.SystemId);

        // [When] it is posted the way the Post action does
        asserterror SendToPosting(EcomSalesHeader);

        // [Then] the post ends with the silent error, one invoice was posted, and the failure after posting is recorded
        _Assert.AreEqual('', GetLastErrorText(), 'The post must end with the silent error');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(FindInvoiceNo(EcomSalesHeader)),
            StrSubstNo('The message should name the posted invoice, got: %1', EcomSalesHeader."Last Posting Error Message"));
        UnbindSubscription(Subs);
    end;

    [Test]
    [HandlerFunctions('CancelPostingSelection')]
    procedure InteractiveCancelledDialogWithStaleLastErrorRecordsNothing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        RunSucceeded: Boolean;
    begin
        // [Scenario] A user starts the Post action and cancels its dialog, after code left a trapped last error
        //            behind. Nothing was posted and no post was tried, so nothing is recorded.
        Initialize(Subs);

        // [Given] a converted ecom order, and a subscriber that leaves a trapped last error before the dialog
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        Subs.LeaveStaleErrorBeforeConfirm(EcomSalesHeader.SystemId);

        // [When] it is posted through Sales-Post (Yes/No) and the Ship/Invoice selection is cancelled
        RunSucceeded := SendToPostingWithDialog(EcomSalesHeader);

        // [Then] nothing was posted and nothing is recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.IsTrue(RunSucceeded, StrSubstNo('SendToPosting result, shown errors: %1', Subs.GetShownErrors()));
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

#endif

    [Test]
    procedure BatchPostWithDeletedEcomDocumentPostsNormally()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        EcomId: Guid;
        BatchRan: Boolean;
    begin
        // [Scenario] A sales order still carries the id of an ecom document that was deleted. Batch posting it works
        //            as before and the hooks do nothing.
        Initialize(Subs);

        // [Given] a converted ecom order whose ecom document is then deleted
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        EcomId := EcomSalesHeader.SystemId;
        EcomSalesHeader.Delete();
        Commit();

        // [When] the sales order is batch posted
        BatchRan := RunBatchPost(EcomSalesHeader."Created Doc No.");

        // [Then] the batch completes and the invoice is posted
        _Assert.IsTrue(BatchRan, StrSubstNo('The batch run should complete, last error: %1', GetLastErrorText()));
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomId);
        _Assert.AreEqual(1, SalesInvoiceHeader.Count(), 'Posted invoices');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure ShopifyEcomFollowUpFailureRecordsAfterPost()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [Scenario] The Shopify import posts a closed order, the invoice is committed, and then a step after
        //            finalizing fails. The import run rolls back, but the ecom document records that the invoice
        //            was posted, and its Posting Status follows the invoice.
        Initialize(Subs);

        // [Given] a converted ecom order, a closed Shopify log entry for it with stored order data, an open posting
        //         period, and a failure in OnAfterFinalizePosting
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        CreateConvertedVoucherOrder(EcomSalesHeader, Subs);
        ShopifyId := EcomSalesHeader."External No.";
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LogEntry."Closed Date-Time" := CreateDateTime(WorkDate(), 120000T);
        LogEntry.Modify();
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, ShopifyOrderJson(ShopifyId));
        SetPostingPeriod(0D, 0D);
        Subs.FailAfterFinalize(EcomSalesHeader.SystemId);

        // [When] the Shopify import processes the log entry
        asserterror Codeunit.Run(Codeunit::"NPR Spfy Ecom Sales Doc Import", LogEntry);
        _Assert.ExpectedError(Subs.MarkerAfterFinalize());

        // [Then] the invoice exists, the message names it and the failure, and the document is Invoiced
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        AssertFollowUpRecorded(EcomSalesHeader, Subs.MarkerAfterFinalize());
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure BatchPostWithRejectedClearRecordsFollowUpAndContinues()
    var
        EcomSalesHeaderA: Record "NPR Ecom Sales Header";
        EcomSalesHeaderB: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        BatchRan: Boolean;
    begin
        // [Scenario] The posting error is cleared inside the post, after the invoice was committed. When that clear
        //            fails, the rest of the post fails like any other step after posting: the invoice stays, the
        //            failure is recorded as a follow-up failure, and the batch goes on to the next order.
        Initialize(Subs);

        // [Given] order A with a recorded posting error and a subscriber that rejects clearing it, and a good order B
        CreateConvertedVoucherOrder(EcomSalesHeaderA, Subs);
        SetRecordedPostingError(EcomSalesHeaderA);
        Subs.RejectPostingErrorClear(EcomSalesHeaderA.SystemId);
        CreateConvertedVoucherOrder(EcomSalesHeaderB, Subs);

        // [When] both are batch posted
        BatchRan := RunBatchPost(EcomSalesHeaderA."Created Doc No." + '|' + EcomSalesHeaderB."Created Doc No.");

        // [Then] the batch completes, A is invoiced with the clear failure recorded as a follow-up failure, and B is
        //        invoiced
        EcomSalesHeaderA.Get(EcomSalesHeaderA."Entry No.");
        EcomSalesHeaderB.Get(EcomSalesHeaderB."Entry No.");
        _Assert.IsTrue(BatchRan, StrSubstNo('The batch run should complete, last error: %1', GetLastErrorText()));
        _Assert.AreEqual(1, Subs.GetPostingErrorClears(), 'Rejected clear attempts');
        AssertFollowUpRecorded(EcomSalesHeaderA, Subs.MarkerRejectedClear());
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeaderB), 'B: posted invoices');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure BatchRejectedRecordWriteContinuesWithNextOrder()
    var
        EcomSalesHeaderA: Record "NPR Ecom Sales Header";
        EcomSalesHeaderB: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        BatchRan: Boolean;
    begin
        // [Scenario] A posting error that cannot be written does not prevent the next order from posting.
        Initialize(Subs);

        // [Given] two orders; the first cannot post or save its error, while the second can post
        CreateConvertedVoucherOrder(EcomSalesHeaderA, Subs);
        CreateConvertedVoucherOrder(EcomSalesHeaderB, Subs);
        MoveSalesDocPostingDateOutOfRange(EcomSalesHeaderA);
        Subs.RejectPostingErrorWrite(EcomSalesHeaderA.SystemId);

        // [When] both orders are batch posted
        BatchRan := RunBatchPost(EcomSalesHeaderA."Created Doc No." + '|' + EcomSalesHeaderB."Created Doc No.");

        // [Then] the batch completes, the writer was reached, nothing is stored, and the next order still posts
        EcomSalesHeaderA.Get(EcomSalesHeaderA."Entry No.");
        _Assert.IsTrue(BatchRan, 'Batch posting must complete');
        _Assert.AreEqual('', EcomSalesHeaderA."Last Posting Error Message", 'The rejected write must not persist');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeaderA), 'The failed order must not be invoiced');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeaderB), 'The next order must be invoiced');
        _Assert.AreEqual(1, Subs.GetPostingErrorWrites(), 'The writer must have been reached');
        UnbindSubscription(Subs);
    end;

    local procedure Initialize(var Subs: Codeunit "NPR Ecom Posting Test Subs")
    var
        SalesSetup: Record "Sales & Receivables Setup";
        EcomAppSetWatch: Codeunit "NPR Ecom App Set Watch";
    begin
        _LibEcom.ResetEcomSetupToDefaults();
        SalesSetup.Get();
        SalesSetup."Post with Job Queue" := false;
        SalesSetup.Modify();
        _TestIntegration.Reset();
        EcomAppSetWatch.ResetForTest();
        SetPostingPeriod(WorkDate() - 30, WorkDate() + 30);
        Subs.SetSkipAutoPost(true);
        Subs.SetSuppressErrorUi();
        BindSubscription(Subs);
        _EcomSentrySubs.Start();
    end;

    local procedure CreateConvertedVoucherOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        ExternalPaymentCode: Code[50];
    begin
        _LibEcom.EnableEcomOrderConfirmation(false);
        _LibEcom.SetMaxDocProcessRetryCount(3);
        _LibPOSMasterData.CreatePartialVoucherType(VoucherType, false);
        ExternalPaymentCode := _LibEcom.CreateGatewayCapturedPaymentMapping();
        _LibEcom.InsertEcomDocumentWithVoucherLineAndPayment(_LibEcom.NextExternalNo('EPC'), VoucherType.Code, _LibEcom.CreateCustomer(), ExternalPaymentCode, 100, EcomSalesHeader);
        Subs.AddTarget(EcomSalesHeader.SystemId);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomCreateVoucherJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Fixture: Creation Status');
        Commit();
    end;

    local procedure RunBatchPost(SalesOrderNoFilter: Text) BatchRan: Boolean
    var
        SalesHeader: Record "Sales Header";
        BatchProcessingMgt: Codeunit "Batch Processing Mgt.";
        SalesBatchPostMgt: Codeunit "Sales Batch Post Mgt.";
    begin
        SalesHeader.SetRange("Document Type", SalesHeader."Document Type"::Order);
        SalesHeader.SetFilter("No.", SalesOrderNoFilter);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::Invoice, true);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::Ship, true);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::"Calculate Invoice Discount", false);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::"Posting Date", 0D);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::"Replace Posting Date", false);
        BatchProcessingMgt.SetParameter(Enum::"Batch Posting Parameter Type"::"Replace Document Date", false);
        SalesBatchPostMgt.SetBatchProcessor(BatchProcessingMgt);
        Commit();
        ClearLastError();
        BatchRan := SalesBatchPostMgt.Run(SalesHeader);
        BatchProcessingMgt.ResetBatchID();
        Commit();
    end;

    local procedure InsertVoucherAndItemOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Body: JsonObject;
        Lines: JsonArray;
        VoucherLine: JsonObject;
        ItemLine: JsonObject;
        Payments: JsonArray;
        Payment: JsonObject;
        ExternalNo: Code[20];
    begin
        _LibEcom.EnableEcomOrderConfirmation(false);
        _LibEcom.SetMaxDocProcessRetryCount(3);
        _LibPOSMasterData.CreatePartialVoucherType(VoucherType, false);
        ExternalNo := _LibEcom.NextExternalNo('EPP');
        Body := _LibEcom.BuildEcomDocumentBody(ExternalNo, 'order', _LibEcom.CreateCustomer());
        VoucherLine.Add('type', 'voucher');
        VoucherLine.Add('voucherType', VoucherType.Code);
        VoucherLine.Add('description', 'Test gift voucher');
        VoucherLine.Add('quantity', 1);
        VoucherLine.Add('unitPrice', 100);
        VoucherLine.Add('vatPercent', 0);
        VoucherLine.Add('lineAmount', 100);
        Lines.Add(VoucherLine);
        ItemLine.Add('type', 'item');
        ItemLine.Add('no', _LibEcom.CreateItem());
        ItemLine.Add('quantity', 1);
        ItemLine.Add('unitPrice', 50);
        ItemLine.Add('vatPercent', 0);
        ItemLine.Add('lineAmount', 50);
        Lines.Add(ItemLine);
        Body.Add('salesDocumentLines', Lines);
        Payment.Add('paymentMethodType', 'paymentGateway');
        Payment.Add('paymentReference', ExternalNo);
        Payment.Add('paymentAmount', 150);
        Payment.Add('externalPaymentMethodCode', _LibEcom.CreateGatewayCapturedPaymentMapping());
        Payments.Add(Payment);
        Body.Add('payments', Payments);
        _LibEcom.SubmitEcomDocumentBody(Body, ExternalNo, EcomSalesHeader);
        Subs.AddTarget(EcomSalesHeader.SystemId);
    end;

    local procedure AutoPostVoucherAndItemOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    begin
        Subs.SetSkipAutoPost(false);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomCreateVoucherJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        Subs.SetSkipAutoPost(true);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
    end;

    local procedure CreatePartiallyInvoicedOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    begin
        InsertVoucherAndItemOrder(EcomSalesHeader, Subs);
        AutoPostVoucherAndItemOrder(EcomSalesHeader, Subs);
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::"Partially Invoiced", EcomSalesHeader."Posting Status", 'Fixture: Posting Status');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Fixture: posted invoices');
        Commit();
    end;

    local procedure FindInvoiceNo(EcomSalesHeader: Record "NPR Ecom Sales Header"): Code[20]
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        SalesInvoiceHeader.FindFirst();
        exit(SalesInvoiceHeader."No.");
    end;

#if not (BC27 or BC28)
    local procedure RunBatchRelease(SalesOrderNoFilter: Text)
    var
        SalesHeader: Record "Sales Header";
        BatchProcessingMgt: Codeunit "Batch Processing Mgt.";
        RecRef: RecordRef;
    begin
        SalesHeader.SetRange("Document Type", SalesHeader."Document Type"::Order);
        SalesHeader.SetFilter("No.", SalesOrderNoFilter);
        RecRef.GetTable(SalesHeader);
        BatchProcessingMgt.SetProcessingCodeunit(Codeunit::"Sales Manual Release");
        Commit();
        BatchProcessingMgt.BatchProcess(RecRef, Enum::"Error Handling Options"::"Show Error");
        Commit();
    end;
#endif

    local procedure DoNotShipItemLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.FindSet(true);
        repeat
            SalesLine.Validate("Qty. to Ship", 0);
            SalesLine.Modify(true);
        until SalesLine.Next() = 0;
        Commit();
    end;

    local procedure RunPostViaJobQueue(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
        JobQueueEntry: Record "Job Queue Entry";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesHeader.Modify();
        JobQueueEntry.Init();
        JobQueueEntry.ID := CreateGuid();
        JobQueueEntry."Object Type to Run" := JobQueueEntry."Object Type to Run"::Codeunit;
        JobQueueEntry."Object ID to Run" := Codeunit::"Sales Post via Job Queue";
        JobQueueEntry."Record ID to Process" := SalesHeader.RecordId();
        JobQueueEntry."User Session ID" := SessionId();
        Commit();
        Codeunit.Run(Codeunit::"Sales Post via Job Queue", JobQueueEntry);
    end;

#if not (BC27 or BC28)
    local procedure SendToPosting(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        Commit();
        exit(SalesHeader.SendToPosting(Codeunit::"Sales-Post"));
    end;

    local procedure SendToPostingWithDialog(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        Commit();
        exit(SalesHeader.SendToPosting(Codeunit::"Sales-Post (Yes/No)"));
    end;

    [StrMenuHandler]
    procedure CancelPostingSelection(Options: Text[1024]; var Choice: Integer; Instruction: Text[1024])
    begin
        Choice := 0;
    end;

    [StrMenuHandler]
    procedure ShipAndInvoiceSelection(Options: Text[1024]; var Choice: Integer; Instruction: Text[1024])
    begin
        Choice := 3;
    end;
#endif

    local procedure AssertFollowUpRecorded(EcomSalesHeader: Record "NPR Ecom Sales Header"; Marker: Text)
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        _Assert.AreEqual(1, SalesInvoiceHeader.Count(), 'Posted invoices');
        SalesInvoiceHeader.FindFirst();
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(SalesInvoiceHeader."No."),
            StrSubstNo('The message should name the posted invoice, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Marker),
            StrSubstNo('The message should carry the follow-up error, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Invoiced, EcomSalesHeader."Posting Status", 'Posting Status');
    end;

    local procedure MoveSalesDocPostingDateOutOfRange(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader."Posting Date" := WorkDate() - 400;
        SalesHeader.Modify();
        Commit();
    end;

    local procedure InsertTempSalesOrderWithRecordedError(var TempSalesHeader: Record "Sales Header" temporary; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader."External No." := _LibEcom.NextExternalNo('TEMP');
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader.Insert(false);
        SetRecordedPostingError(EcomSalesHeader);

        TempSalesHeader."Document Type" := TempSalesHeader."Document Type"::Order;
        TempSalesHeader."No." := EcomSalesHeader."External No.";
        TempSalesHeader."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        TempSalesHeader.Insert(false);
    end;

    local procedure SetRecordedPostingError(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Last Posting Error Message" := 'A recorded posting error';
        EcomSalesHeader.Modify();
        Commit();
    end;

    local procedure SetPostingPeriod(AllowFrom: Date; AllowTo: Date)
    var
        GLSetup: Record "General Ledger Setup";
    begin
        GLSetup.Get();
        GLSetup."Allow Posting From" := AllowFrom;
        GLSetup."Allow Posting To" := AllowTo;
        GLSetup.Modify();
        Commit();
    end;

    local procedure CountInvoices(EcomSalesHeader: Record "NPR Ecom Sales Header"): Integer
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        exit(SalesInvoiceHeader.Count());
    end;

    local procedure ShopifyOrderJson(ShopifyId: Text) Result: JsonToken
    var
        Builder: TextBuilder;
    begin
        Builder.Append('{"data":{"order":{');
        Builder.Append('"id":"gid://shopify/Order/' + ShopifyId + '","name":"#' + ShopifyId + '","number":1001,"taxesIncluded":false,"created_at":"2026-11-01T10:00:00Z","createdAt":"2026-11-01T10:00:00Z","closedAt":"2026-11-01T11:00:00Z",');
        Builder.Append('"customer":{"firstName":"Test","lastName":"Buyer","defaultAddress":{"phone":null}},');
        Builder.Append('"lineItems":[],"fulfillments":[],"shippingLines":[],');
        Builder.Append('"transactions":[{"id":"gid://shopify/OrderTransaction/1","kind":"AUTHORIZATION","status":"SUCCESS",');
        Builder.Append('"amountSet":{"presentmentMoney":{"amount":"100","currencyCode":"USD"},"shopMoney":{"amount":"100","currencyCode":"USD"}}}]');
        Builder.Append('}}}');
        Result.ReadFrom(Builder.ToText());
    end;
}
