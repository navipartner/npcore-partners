codeunit 85613 "NPR Ecom Posting Error Tests"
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
    procedure AutoPostInClosedPeriodRecordsPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] The order job converts an order whose automatic post fails on a closed posting period. The
        //            document stays converted, and the posting error is recorded on it.
        Initialize();

        // [Given] a captured voucher order with its voucher issued, and a closed posting period
        CreateVoucherOrder(EcomSalesHeader);
        Subs.AddTarget(EcomSalesHeader.SystemId);
        BindSubscription(Subs);
        ClosePostingPeriod();

        // [When] the order job converts and posts it
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        // [Then] the document is Created, not invoiced, its sales order is still open, and the posting error is recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Pending, EcomSalesHeader."Posting Status", 'Posting Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Error Message", 'A failed post is not a conversion error');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(SalesHeader.FieldCaption("Posting Date")),
            StrSubstNo('The posting error should name the posting date, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.IsTrue(SalesOrderExists(EcomSalesHeader), 'The sales order should still exist');
        _Assert.AreEqual(1, Subs.GetPostCalls(), 'Post attempts');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure OrderJobSkipsConvertedOrderWithPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        FirstMessage: Text;
        FirstRetryCount: Integer;
    begin
        // [Scenario] The order job does not retry posting an already converted order.

        // [Given] an order the job converted but could not post in a closed period
        Initialize();
        CreateVoucherOrder(EcomSalesHeader);
        Subs.AddTarget(EcomSalesHeader.SystemId);
        BindSubscription(Subs);
        ClosePostingPeriod();
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Fixture: Creation Status');
        _Assert.AreEqual(1, Subs.GetPostCalls(), 'Fixture: one post attempt');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Fixture: no posted invoices');
        FirstMessage := EcomSalesHeader."Last Posting Error Message";
        FirstRetryCount := EcomSalesHeader."Process Retry Count";
        _Assert.IsTrue(FirstMessage.Contains(SalesHeader.FieldCaption("Posting Date")), 'Fixture: the posting date error was recorded');

        // [When] the order job runs again
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        // [Then] it does not try to post the converted document again, and the message is unchanged
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, Subs.GetPostCalls(), 'Post attempts');
        _Assert.AreEqual(FirstRetryCount, EcomSalesHeader."Process Retry Count", 'Process Retry Count after the second pass');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Pending, EcomSalesHeader."Posting Status", 'Posting Status');
        _Assert.AreEqual(FirstMessage, EcomSalesHeader."Last Posting Error Message", 'Message after the second pass');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure AutoPostSuccessRecordsNothing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] A successful automatic post records no posting error, even though code inside the post leaves
        //            a trapped last error behind.
        Initialize();

        // [Given] a captured voucher order with its voucher issued, an open posting period, and a subscriber that
        //         leaves a trapped last error during the post
        CreateVoucherOrder(EcomSalesHeader);
        Subs.LeaveStaleErrorDuringPost(EcomSalesHeader.SystemId);
        BindSubscription(Subs);

        // [When] the order job converts and posts it
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        // [Then] it is invoiced and no posting error is recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Invoiced, EcomSalesHeader."Posting Status", 'Posting Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure FailedStatusRefreshKeepsAfterPostMessage()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] The invoice is committed and the Posting Status update after it fails, both inside the post and
        //            again when the recorder refreshes the status. The message naming the invoice is kept, because it
        //            is committed before the refresh runs.
        Initialize();

        // [Given] a voucher order whose Posting Status update fails
        CreateVoucherOrder(EcomSalesHeader);
        Subs.FailStatusRefresh(EcomSalesHeader.SystemId);
        BindSubscription(Subs);

        // [When] the order job converts and posts it
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        // [Then] the conversion succeeded, one invoice exists, the message names it and the failed update, both
        //        updates were tried, and the status stays Pending
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Error Message", 'A failed refresh is not a conversion error');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(LastInvoiceNo(EcomSalesHeader)),
            StrSubstNo('The message should name the posted invoice, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Subs.MarkerStatusRefresh()),
            StrSubstNo('The message should carry the failed update, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.AreEqual(2, Subs.GetStatusRefreshCalls(), 'Posting Status updates tried');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Pending, EcomSalesHeader."Posting Status", 'Posting Status');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure PrepareFailureRecordsError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        // [Scenario] The automatic post fails while preparing the sales order, before Sales-Post runs. The failure
        //            is recorded and the document stays converted.
        Initialize();

        // [Given] a voucher order whose preparation for posting fails
        CreateVoucherOrder(EcomSalesHeader);
        Subs.FailAfterPrepare(EcomSalesHeader.SystemId);
        BindSubscription(Subs);

        // [When] the order job converts and posts it
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        // [Then] nothing is invoiced, the document is Created, and the message carries the failure
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Subs.MarkerAfterPrepare()),
            StrSubstNo('The message should carry the preparation error, got: %1', EcomSalesHeader."Last Posting Error Message"));
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure PostWithMissingSalesOrderRecordsSalesOrderNotFound()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        Posted: Boolean;
        SalesOrderNotFoundTxt: Label 'No sales order was found for ecommerce document %1, so it was not posted.', Locked = true;
    begin
        // [Scenario] A converted document whose sales order cannot be found is not posted, and that is recorded.
        Initialize();

        // [Given] a Created ecom document with virtual items and no sales order carrying its id
        CreateCreatedHeaderWithoutSalesOrder(EcomSalesHeader);

        // [When] it is posted
        Posted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);

        // [Then] the post reports failure and the message says the sales order was not found
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.IsFalse(Posted, 'PostEcomSalesDoc result');
        _Assert.AreEqual(StrSubstNo(SalesOrderNotFoundTxt, EcomSalesHeader."External No."), EcomSalesHeader."Last Posting Error Message", 'Stored message');
    end;

    [Test]
    procedure RejectedRecordWriteStoresNoPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Posted: Boolean;
    begin
        // [Scenario] A rejected write leaves the document converted with no stored posting error, and the posting and writer
        //            exceptions retain their own throw sites and omit both raw errors.

        // [Given] Posting a converted order fails before Sales-Post runs its checks, and saving that failure also raises.
        Initialize();
        CreateConvertedVoucherOrder(EcomSalesHeader, SalesHeader, Subs);
        Subs.FailBeforePost(EcomSalesHeader.SystemId, 'MARKER-POSTING failed before the rejected write');
        Subs.RejectPostingErrorWrite(EcomSalesHeader.SystemId);
        Subs.SetSkipAutoPost(false);

        // [Given] warnings are not suppressed: whatever the post sends is serialized for real and captured instead of sent
        _EcomSentrySubs.Stop();
        SentryCapture.Start();

        // [When] it is posted
        Posted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);
        SentryCapture.Stop();
        _EcomSentrySubs.Start();

        // [Then] the post reports failure, the document is Created and nothing is stored
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.IsFalse(Posted, 'PostEcomSalesDoc result');
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');

        // [Then] Each exception retains its own throw site, and neither raw error reaches any payload.
        _Assert.AreEqual(1, Subs.GetPostingErrorWrites(), 'The subscriber must reject one posting-error write');
        _Assert.IsTrue(SentryCapture.HasExceptionFrames('salesdoc.post persist_failed', 'WatchPostingErrorWrite'), 'The persist_failed exception must retain the throw site WatchPostingErrorWrite');
        _Assert.IsTrue(SentryCapture.HasExceptionFrames('salesdoc.post sales_post_failed', 'CountAndFailBeforePost'), 'The original posting exception must retain the throw site CountAndFailBeforePost');
        _Assert.IsFalse(SentryCapture.Contains('MARKER-POSTING'), 'Raw posting error text must not reach Sentry');
        _Assert.IsFalse(SentryCapture.Contains('MARKER-REJECTED'), 'Raw writer error text must not reach Sentry');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RepeatedRejectedRecordWriteReturnsPersistFailed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        StoredHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Outcome: Enum "NPR Ecom Post Outcome";
    begin
        // [Scenario] Two rejected posting-error writes warn once and the repeated write still reports PersistFailed.

        // [Given] a converted order whose first post fails and whose posting-error write is rejected
        Initialize();
        CreateOrderWithRejectedPostingErrorWrite(EcomSalesHeader, SalesHeader, Subs);
        _Assert.IsFalse(EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader), 'Fixture: the first posting attempt should fail');
        StoredHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('', StoredHeader."Last Posting Error Message", 'Fixture: no error was stored');
        _Assert.AreEqual(1, Subs.GetPostingErrorWrites(), 'Fixture: one rejected writer attempt');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('persist_failed'), 'The first rejected write must warn');

        // [When] the recorder is called again in the same session
        Outcome := EcomPostingResult.SavePostingResult(EcomSalesHeader, SalesHeader, EcomPostingResult.CountPostedDocuments(SalesHeader), true, 'A posting error');

        // [Then] the second write reports PersistFailed without storing an error or warning again
        _Assert.AreEqual(Outcome::PersistFailed, Outcome, 'Outcome');
        StoredHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('', StoredHeader."Last Posting Error Message", 'Last Posting Error Message after the direct call');
        _Assert.AreEqual(2, Subs.GetPostingErrorWrites(), 'The recorder must attempt to write the error again');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('persist_failed'), 'The repeated rejected write must not warn again');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure SaveInCallersWriteTransactionSkipsWithoutStoppingCaller()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Outcome: Enum "NPR Ecom Post Outcome";
        CallerReference: Text[35];
    begin
        // [Scenario] A failed post is saved while the caller still has uncommitted writes, as when a batch subscriber
        //            wrote after the post. The error writer commits in its own trapped run, which BC refuses inside an
        //            open write transaction, so the save is skipped and the caller keeps running with its write intact.

        // [Given] a converted voucher order and an uncommitted write by the caller on its sales order
        Initialize();
        CreateConvertedVoucherOrder(EcomSalesHeader, SalesHeader, Subs);
        Commit();
        CallerReference := 'CALLER-WRITE';
        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        SalesHeader."Your Reference" := CallerReference;
        SalesHeader.Modify();

        // [When] a failed post of the order is saved, where any commit raises an error
        Outcome := SaveFailedPostWithoutCommitting(EcomSalesHeader, SalesHeader);

        // [Then] no error escapes, nothing was committed, the outcome is PersistFailed, the caller's transaction is still
        //        open with its write, and no posting error is stored on the document
        _Assert.AreEqual(Outcome::PersistFailed, Outcome, 'Outcome');
        _Assert.IsTrue(Database.IsInWriteTransaction(), 'The save must leave the caller''s write transaction open');
        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        _Assert.AreEqual(CallerReference, SalesHeader."Your Reference", 'The caller''s write must survive');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure SaveAfterCallersUpdLockReadSkipsWithoutStoppingCaller()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Outcome: Enum "NPR Ecom Post Outcome";
    begin
        // [Scenario] A failed post is saved after the caller read its sales order with an update lock and wrote nothing.
        //            That read alone opens a write transaction in which BC refuses the error writer's trapped run, so
        //            the save is skipped and the caller keeps running.

        // [Given] a converted voucher order whose sales order the caller has read with an update lock
        Initialize();
        CreateConvertedVoucherOrder(EcomSalesHeader, SalesHeader, Subs);
        Commit();
        SalesHeader.ReadIsolation := SalesHeader.ReadIsolation::UpdLock;
        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");

        // [When] a failed post of the order is saved, where any commit raises an error
        Outcome := SaveFailedPostWithoutCommitting(EcomSalesHeader, SalesHeader);

        // [Then] no error escapes, nothing was committed, the outcome is PersistFailed, the caller's transaction is still
        //        open, and no posting error is stored on the document
        _Assert.AreEqual(Outcome::PersistFailed, Outcome, 'Outcome');
        _Assert.IsTrue(Database.IsInWriteTransaction(), 'The save must leave the caller''s transaction open');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [CommitBehavior(CommitBehavior::Error)]
    local procedure SaveFailedPostWithoutCommitting(var EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"): Enum "NPR Ecom Post Outcome"
    var
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
    begin
        exit(EcomPostingResult.SavePostingResult(EcomSalesHeader, SalesHeader, EcomPostingResult.CountPostedDocuments(SalesHeader), true, 'A posting error'));
    end;

    [Test]
    procedure LongPostingErrorIsStoredAsPrefix()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        LongError: Text;
        Posted: Boolean;
    begin
        // [Scenario] A posting error longer than the field is stored as its first 500 characters.

        // [Given] a converted voucher order (automatic post skipped) whose post fails with an 800-character error, the last
        //         300 characters of which differ from the first 500
        Initialize();
        LongError := CreateConvertedOrderFailingWithLongError(EcomSalesHeader, SalesHeader, Subs);

        // [When] it is posted
        Posted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);

        // [Then] the post fails and the stored message is the first 500 characters of the error
        _Assert.IsFalse(Posted, 'The posting attempt should fail with the long error');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(CopyStr(LongError, 1, MaxStrLen(EcomSalesHeader."Last Posting Error Message")), EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RepeatedLongPostingErrorIsWrittenOnce()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        LongError: Text;
        FirstPosted: Boolean;
        SecondPosted: Boolean;
    begin
        // [Scenario] A posting error longer than the field that repeats on the next attempt is not written again.

        // [Given] a converted voucher order (automatic post skipped) whose post fails with an 800-character error, the last
        //         300 characters of which differ from the first 500
        Initialize();
        LongError := CreateConvertedOrderFailingWithLongError(EcomSalesHeader, SalesHeader, Subs);

        // [When] it is posted twice and fails the same way
        FirstPosted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);
        SecondPosted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);

        // [Then] both attempts ran and failed, the posting error was written once, and the stored message is unchanged
        _Assert.IsFalse(FirstPosted, 'The first posting attempt should fail with the long error');
        _Assert.IsFalse(SecondPosted, 'The second posting attempt should fail with the same long error');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(2, Subs.GetPostCalls(), 'Post attempts');
        _Assert.AreEqual(1, Subs.GetPostingErrorWrites(), 'Writes of the posting error');
        _Assert.AreEqual(CopyStr(LongError, 1, MaxStrLen(EcomSalesHeader."Last Posting Error Message")), EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message after the second attempt');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure LaterDifferentFailureReplacesRecordedError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        Marker: Text;
    begin
        // [Scenario] The recorded cause is fixed and the next attempt fails for a different reason. The new error
        //            replaces the recorded one.
        Initialize();

        // [Given] an order whose automatic post failed on a closed posting period, the period opened again, and a
        //         different error raised before posting
        CreateOrderWithFailedAutoPost(EcomSalesHeader);
        SetPostingPeriod(0D, 0D);
        Marker := 'MARKER-SECOND a different failure before posting';
        Subs.FailBeforePost(EcomSalesHeader.SystemId, Marker);
        BindSubscription(Subs);

        // [When] it is posted again
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        _Assert.IsFalse(EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader), 'The retry should fail with the new posting error');

        // [Then] nothing is invoiced and the message carries the new error instead of the posting date one
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Marker),
            StrSubstNo('The message should carry the new error, got: %1', EcomSalesHeader."Last Posting Error Message"));
        _Assert.IsFalse(EcomSalesHeader."Last Posting Error Message".Contains(SalesHeader.FieldCaption("Posting Date")),
            StrSubstNo('The fixed cause should be gone, got: %1', EcomSalesHeader."Last Posting Error Message"));
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure ManualPostAfterFixClearsPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
    begin
        // [Scenario] After the cause is fixed, a manual post of the sales order invoices it and clears the
        //            recorded posting error.
        Initialize();

        // [Given] an order whose automatic post failed on a closed posting period, and the period opened again
        CreateOrderWithFailedAutoPost(EcomSalesHeader);
        SetPostingPeriod(0D, 0D);

        // [When] the sales order is posted (ship and invoice)
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        Codeunit.Run(Codeunit::"Sales-Post", SalesHeader);

        // [Then] it is invoiced and the message is cleared
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
    end;

    [Test]
    procedure PostWithSuppressedCommitClearsWithoutCommitting()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        HeaderDims: JsonArray;
        LineDims: JsonArray;
    begin
        // [Scenario] A caller posts with commits suppressed, so the whole post stays in the caller's write transaction.
        //            The posting error is cleared inside that transaction, and clearing it commits nothing.
        Initialize();

        // [Given] a converted return order with a recorded posting error
        _LibEcom.InsertEcomDocumentWithDimensions(_LibEcom.NextExternalNo('EPS'), 'returnOrder', _LibEcom.CreateItem(), _LibEcom.CreateCustomer(), HeaderDims, LineDims, EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesRetOrderProcJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Last Posting Error Message" := 'A recorded posting error';
        EcomSalesHeader.Modify();
        Commit();

        // [When] the return order is received and invoiced with commits suppressed, where any commit raises an error
        SalesHeader.Get(SalesHeader."Document Type"::"Return Order", EcomSalesHeader."Created Doc No.");
        PostWithSuppressedCommit(SalesHeader);

        // [Then] the post did not commit, a credit memo exists and the message is cleared
        _Assert.IsTrue(Database.IsInWriteTransaction(), 'The post must leave the caller''s write transaction open');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        SalesCrMemoHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        _Assert.AreEqual(1, SalesCrMemoHeader.Count(), 'Posted credit memos');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
    end;

    [CommitBehavior(CommitBehavior::Error)]
    local procedure PostWithSuppressedCommit(var SalesHeader: Record "Sales Header")
    var
        SalesPost: Codeunit "Sales-Post";
    begin
        SalesHeader.Receive := true;
        SalesHeader.Invoice := true;
        SalesPost.SetSuppressCommit(true);
        SalesPost.Run(SalesHeader);
    end;

    [Test]
    procedure AutoPostWithEmptyErrorRecordsStaticMessage()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        EmptyPostingErrorTxt: Label 'Posting failed without an error message.', Locked = true;
    begin
        // [Scenario] The automatic post fails with an empty error text, as Error('') from Error Message Management or a
        //            subscriber leaves it. The failure is still recorded, with a static message.
        Initialize();

        // [Given] a captured voucher order with its voucher issued, and a subscriber that raises an empty error when
        //         it is posted
        CreateVoucherOrder(EcomSalesHeader);
        Subs.FailBeforePost(EcomSalesHeader.SystemId, '');
        BindSubscription(Subs);

        // [When] the order job converts and posts it
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);

        // [Then] the document is Created, not invoiced, and the static message is recorded
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(EmptyPostingErrorTxt, EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure ShipOnlyPostKeepsPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        RecordedMessage: Text;
    begin
        // [Scenario] A post that only ships invoices nothing, so the recorded posting error stays.
        Initialize();

        // [Given] an order whose automatic post failed on a closed posting period, and the period opened again
        CreateOrderWithFailedAutoPost(EcomSalesHeader);
        RecordedMessage := EcomSalesHeader."Last Posting Error Message";
        SetPostingPeriod(0D, 0D);

        // [When] the sales order is posted with Ship only
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader.Ship := true;
        SalesHeader.Invoice := false;
        Codeunit.Run(Codeunit::"Sales-Post", SalesHeader);

        // [Then] nothing is invoiced and the message is kept
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(RecordedMessage, EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
    end;

    [Test]
    procedure CueCountsAnOrderFailedToPost()
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        CountBefore: Integer;
    begin
        // [Scenario] The cue counts a converted order with virtual items that is still unposted and has a recorded
        //            posting error.

        // [Given] the count of orders that failed to post
        Initialize();
        CountBefore := CueOrdersFailedToPost(RetailSalesCue);

        // [When] one more such order exists
        InsertOrderFailedToPost(0);

        // [Then] the cue counts it
        _Assert.AreEqual(CountBefore + 1, CueOrdersFailedToPost(RetailSalesCue), 'The cue must count the order that failed to post');
    end;

    [Test]
    procedure CueCountsAnOrderFailedToPostInAnotherBucket()
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        CountBefore: Integer;
    begin
        // [Scenario] The cue counts an order that failed to post in a bucket other than the first.

        // [Given] the count of orders that failed to post
        Initialize();
        CountBefore := CueOrdersFailedToPost(RetailSalesCue);

        // [When] one more such order exists in another bucket
        InsertOrderFailedToPost(1);

        // [Then] the cue counts it
        _Assert.AreEqual(CountBefore + 1, CueOrdersFailedToPost(RetailSalesCue), 'The cue must count the order that failed to post in another bucket');
    end;

    [Test]
    procedure CueIgnoresDocumentsThatAreNotOrdersFailedToPost()
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        Description: Text;
        CountBefore: Integer;
        Index: Integer;
    begin
        // [Scenario] The cue counts no document that differs in one field from an order that failed to post.

        // [Given] the count of orders that failed to post, and one more such order that the cue counts
        Initialize();
        CountBefore := CueOrdersFailedToPost(RetailSalesCue);
        InsertOrderFailedToPost(0);
        _Assert.AreEqual(CountBefore + 1, CueOrdersFailedToPost(RetailSalesCue), 'Fixture: the cue must count the order that failed to post');

        // [When] seven documents are added one by one, each differing in one field from an order that failed to post
        // [Then] the cue still counts only that order after each of them
        for Index := 1 to DocumentsTheCueIgnores() do begin
            InsertDocumentTheCueIgnores(Index, Description);
            _Assert.AreEqual(CountBefore + 1, CueOrdersFailedToPost(RetailSalesCue), StrSubstNo('The cue must not count %1', Description));
        end;
    end;

    [Test]
    procedure DrillDownListsOnlyOrdersFailedToPost()
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        Activities: TestPage "NPR Activities";
        EcomSalesDocuments: TestPage "NPR Ecom Sales Documents";
        NotCounted: Dictionary of [Code[20], Text];
        Counted: Code[20];
        CountedInAnotherBucket: Code[20];
        ExternalNo: Code[20];
        Description: Text;
        CueCount: Integer;
        Index: Integer;
    begin
        // [Scenario] The drill-down of the cue lists the orders the cue counts, in any bucket, and nothing else.

        // [Given] two orders that failed to post, in different buckets, seven documents that differ from them in one
        //         field each, and the count of the cue
        Initialize();
        Counted := InsertOrderFailedToPost(0);
        CountedInAnotherBucket := InsertOrderFailedToPost(1);
        for Index := 1 to DocumentsTheCueIgnores() do begin
            ExternalNo := InsertDocumentTheCueIgnores(Index, Description);
            NotCounted.Add(ExternalNo, Description);
        end;
        CueCount := CueOrdersFailedToPost(RetailSalesCue);

        // [When] the drill-down of the cue is opened on the activities page
        Activities.OpenView();
        EcomSalesDocuments.Trap();
        Activities."Ecom Virt. Item Post Failures".Drilldown();

        // [Then] the list has as many rows as the cue counts, with both orders and none of the other seven documents
        _Assert.AreEqual(CueCount, CountRows(EcomSalesDocuments), 'The drill-down must list as many documents as the cue counts');
        _Assert.IsTrue(IsListed(EcomSalesDocuments, Counted), 'The drill-down must list the order that failed to post');
        _Assert.IsTrue(IsListed(EcomSalesDocuments, CountedInAnotherBucket), 'The drill-down must list the order that failed to post in another bucket');
        foreach ExternalNo in NotCounted.Keys() do
            _Assert.IsFalse(IsListed(EcomSalesDocuments, ExternalNo), StrSubstNo('The drill-down must not list %1', NotCounted.Get(ExternalNo)));
        EcomSalesDocuments.Close();
        Activities.Close();
    end;

    [Test]
    procedure BackgroundTaskReturnsCountOfOrdersFailedToPost()
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        Activities: TestPage "NPR Activities";
        Description: Text;
        CountBefore: Integer;
        TaskCount: Integer;
        Index: Integer;
    begin
        // [Scenario] The background task of the activities page returns the count of orders that failed to post, in any
        //            bucket, and counts no other document.

        // [Given] the count of orders that failed to post, then two more such orders in different buckets and seven
        //         documents that differ from them in one field each
        Initialize();
        CountBefore := CueOrdersFailedToPost(RetailSalesCue);
        InsertOrderFailedToPost(0);
        InsertOrderFailedToPost(1);
        for Index := 1 to DocumentsTheCueIgnores() do
            InsertDocumentTheCueIgnores(Index, Description);

        // [When] the activities page is opened and its background task has run
        Activities.OpenView();
        TaskCount := OrdersFailedToPostFromBackgroundTask(Activities);

        // [Then] the task returns two more than the count before
        _Assert.AreEqual(CountBefore + 2, TaskCount, 'The background task of the activities page must count the two orders that failed to post and no other document');
        Activities.Close();
    end;

    [Test]
    procedure ActivitiesPageCountsANewOrderFailedToPost()
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        CountBefore: Integer;
    begin
        // [Scenario] The activities page displays one more after another order fails to post.

        // [Given] one more committed converted order with virtual items that is unposted and has a recorded posting error
        Initialize();
        CountBefore := CueOrdersFailedToPost(RetailSalesCue);
        InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Created, true, EcomSalesHeader."Posting Status"::Pending, 'A posting error', 0);
        Commit();

        // [When] the activities page is opened
        // [Then] it displays one more
        _Assert.AreEqual(CountBefore + 1, DisplayedOrdersFailedToPost(), 'The activities page must display the order that failed to post');
    end;

    [Test]
    procedure DeletingTheSalesOrderCancelsAndClearsRecordedPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
    begin
        // [Scenario] Deleting the unposted sales order of an ecom document cancels the document. The posting error
        //            recorded on it no longer applies and is cleared.
        Initialize();

        // [Given] a Created ecom document of the current API version with a recorded posting error, and its sales order
        // [When] the sales order is deleted
        DeleteSalesOrderOfDocumentWithRecordedError(EcomSalesDocImplV2.GetApiVersion(), EcomSalesHeader);

        // [Then] the document is cancelled and its posting error is cleared
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Canceled, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
    end;

    [Test]
    procedure DeletingTheSalesOrderOfALegacyDocumentClearsRecordedPostingError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        // [Scenario] Deleting the unposted sales order of a legacy ecom document, which has no API version, cancels the
        //            document the same way and clears its recorded posting error.
        Initialize();

        // [Given] a Created legacy ecom document with a recorded posting error, and its sales order
        // [When] the sales order is deleted
        DeleteSalesOrderOfDocumentWithRecordedError(0D, EcomSalesHeader);

        // [Then] the document is cancelled and its posting error is cleared
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Canceled, EcomSalesHeader."Creation Status", 'Creation Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
    end;

    [Test]
    procedure RecoveryStatusRefreshLoggingFailureKeepsOriginalError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FilteredHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        Posted: Boolean;
    begin
        // [Scenario] When the invoice is posted but a step after it fails, and then both the Posting Status refresh and its
        //            warning fail, posting still reports failure and the stored message keeps the original error.

        // [Given] a converted voucher order whose post fails after finalize, whose status refresh fails, and whose warnings raise
        Initialize();
        CreateOrderWithFailingRecoveryStatusRefresh(EcomSalesHeader, SalesHeader, Subs);

        // [When] it is posted
        Posted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);

        // [Then] the follow-up failure is recorded once, and one warning was attempted for each of the two failures
        _Assert.IsFalse(Posted, 'The original follow-up failure must remain a failed result');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Committed invoice count');
        _Assert.IsFalse(SalesOrderExists(EcomSalesHeader), 'The fully invoiced sales order should be deleted');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Pending, EcomSalesHeader."Posting Status", 'Failed refresh leaves the status Pending');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(LastInvoiceNo(EcomSalesHeader)), 'Stored message identifies the invoice');
        _Assert.IsTrue(EcomSalesHeader."Last Posting Error Message".Contains(Subs.MarkerAfterFinalize()), 'Stored message retains the original follow-up error');
        _Assert.IsFalse(EcomSalesHeader."Last Posting Error Message".Contains(Subs.MarkerStatusRefresh()), 'The refresh error must not replace the original message');
        EcomPostingResult.SetOrdersFailedToPostFilter(FilteredHeader);
        FilteredHeader.SetRange("Entry No.", EcomSalesHeader."Entry No.");
        _Assert.IsFalse(FilteredHeader.IsEmpty(), 'Logging must not change the cue state');
        _Assert.AreEqual(1, Subs.GetRecoveryStatusRefreshFailures(), 'Recovery failures');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_refresh_failed'), 'Status refresh warning');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('sales_post_failed'), 'Original posting warning');
        _Assert.AreEqual(2, _EcomSentrySubs.Attempts(), 'Separate original and recovery warnings');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure FailedRecoveryStatusRefreshSendsNoRawErrorText()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Posted: Boolean;
    begin
        // [Scenario] When the invoice is posted, a step after it fails and the Posting Status refresh fails too, no Sentry
        //            payload sent for the post carries the raw text of the refresh error or of the follow-up error.

        // [Given] a converted voucher order whose post fails after finalize and whose status refresh fails
        Initialize();
        CreateOrderWithFailingRecoveryStatusRefresh(EcomSalesHeader, SalesHeader, Subs);

        // [Given] warnings are not suppressed and none raises: whatever the post sends is serialized for real and
        //         captured instead of sent
        _EcomSentrySubs.Stop();
        SentryCapture.Start();

        // [When] it is posted
        Posted := EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);
        SentryCapture.Stop();
        _EcomSentrySubs.Start();

        // [Then] the post and the status refresh failed, and Sentry serialized both warnings
        _Assert.IsFalse(Posted, 'PostEcomSalesDoc result');
        _Assert.AreEqual(1, Subs.GetRecoveryStatusRefreshFailures(), 'Recovery failures');
        _Assert.IsTrue(SentryCapture.HasExceptionFrames('salesdoc.post status_refresh_failed', 'CountAndFailStatusRefresh'), 'The status_refresh_failed exception must retain the throw site CountAndFailStatusRefresh');
        _Assert.IsTrue(SentryCapture.HasExceptionFrames('salesdoc.post sales_post_failed', 'OnFailAfterFinalize'), 'The sales_post_failed exception must retain the throw site OnFailAfterFinalize');

        // [Then] no payload holds the raw text of the refresh error or of the follow-up error
        _Assert.IsFalse(SentryCapture.Contains('MARKER-REFRESH'), 'Raw refresh error text must not reach Sentry');
        _Assert.IsFalse(SentryCapture.Contains('MARKER-FINALIZE'), 'Raw follow-up error text must not reach Sentry');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RepeatedRecoveryStatusRefreshFailureKeepsOutcome()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        Outcome: Enum "NPR Ecom Post Outcome";
        RecordedMessage: Text;
    begin
        // [Scenario] Repeating failed recovery preserves the FollowUpFailed outcome and the original error without warning again.

        // [Given] a post that recorded a follow-up error and failed to refresh the posting status
        Initialize();
        CreateOrderWithFailingRecoveryStatusRefresh(EcomSalesHeader, SalesHeader, Subs);
        _Assert.IsFalse(EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader), 'Fixture: posting must report the follow-up failure');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, Subs.GetRecoveryStatusRefreshFailures(), 'Fixture: one recovery failure');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_refresh_failed'), 'The first recovery failure must warn');
        RecordedMessage := EcomSalesHeader."Last Posting Error Message";
        _Assert.IsTrue(RecordedMessage.Contains(Subs.MarkerAfterFinalize()), 'Fixture: original follow-up error was stored');

        // [When] the same result is saved again in the same session
        Outcome := EcomPostingResult.SavePostingResult(EcomSalesHeader, SalesHeader, 0, true, Subs.MarkerAfterFinalize());

        // [Then] the refresh fails again without another warning, and the original outcome and stored error survive
        _Assert.AreEqual(Outcome::FollowUpFailed, Outcome, 'Recovery or logging failure must not change the posting outcome');
        _Assert.AreEqual(2, Subs.GetRecoveryStatusRefreshFailures(), 'The repeated recovery must reach the failure');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('status_refresh_failed'), 'The repeated recovery failure must not warn again');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(RecordedMessage, EcomSalesHeader."Last Posting Error Message", 'Original stored message after retry');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure ZeroAmountDeferredLinePostsWithoutDeferral()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        FreeSalesInvoiceLine: Record "Sales Invoice Line";
        PaidSalesInvoiceLine: Record "Sales Invoice Line";
        Lines: JsonArray;
        ItemNo: Code[20];
    begin
        // [Scenario] An ecom sales order has a free line and a paid line of an item with a default deferral template.
        //            The order posts. The free line posts without a deferral, and the paid line keeps its deferral.
        Initialize();

        // [Given] a converted ecom order with a free line and a line priced 100 of an item with a default deferral template
        ItemNo := CreateDeferredItem();
        AddItemLine(Lines, ItemNo, 0, 0);
        AddItemLine(Lines, ItemNo, 100, 100);
        CreateConvertedOrder(Lines, EcomSalesHeader, SalesHeader);

        // [When] the sales order is posted (ship and invoice)
        ShipAndInvoice(SalesHeader);

        // [Then] the free invoice line has no deferral, the paid invoice line has its deferral schedule,
        //        and no deferral schedule is left behind for the sales order
        FindInvoiceLine(EcomSalesHeader, 0, FreeSalesInvoiceLine);
        FindInvoiceLine(EcomSalesHeader, 100, PaidSalesInvoiceLine);
        _Assert.AreEqual('', FreeSalesInvoiceLine."Deferral Code", 'The free invoice line must have no deferral code');
        _Assert.IsFalse(PostedDeferralExists(FreeSalesInvoiceLine), 'The free invoice line must have no posted deferral schedule');
        _Assert.AreEqual(DeferralCode(), PaidSalesInvoiceLine."Deferral Code", 'The paid invoice line must keep its deferral code');
        _Assert.IsTrue(PostedDeferralExists(PaidSalesInvoiceLine), 'The paid invoice line must have a posted deferral schedule');
        _Assert.IsFalse(DeferralScheduleExists(SalesHeader), 'No deferral schedule may be left for the sales order');
    end;

    [Test]
    procedure FullyDiscountedDeferredLinePostsWithoutDeferral()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceLine: Record "Sales Invoice Line";
        Lines: JsonArray;
    begin
        // [Scenario] An ecom sales order line of an item with a default deferral template is priced 100 and discounted
        //            to 0, as with a 100% coupon. The order posts and the line posts without a deferral.
        Initialize();

        // [Given] a converted ecom order with a line priced 100 and a line amount of 0
        AddItemLine(Lines, CreateDeferredItem(), 100, 0);
        CreateConvertedOrder(Lines, EcomSalesHeader, SalesHeader);

        // [When] the sales order is posted (ship and invoice)
        ShipAndInvoice(SalesHeader);

        // [Then] the invoice line keeps its price, and has no deferral code and no posted deferral schedule
        FindInvoiceLine(EcomSalesHeader, 0, SalesInvoiceLine);
        _Assert.AreEqual(100, SalesInvoiceLine."Unit Price", 'Fixture: the line must keep its unit price of 100');
        _Assert.AreEqual('', SalesInvoiceLine."Deferral Code", 'The discounted invoice line must have no deferral code');
        _Assert.IsFalse(PostedDeferralExists(SalesInvoiceLine), 'The discounted invoice line must have no posted deferral schedule');
    end;

    [Test]
    procedure ZeroAmountLinePricedBeforePostingKeepsDeferral()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesInvoiceLine: Record "Sales Invoice Line";
        Lines: JsonArray;
    begin
        // [Scenario] A free ecom sales order line of an item with a default deferral template gets a price on the
        //            sales order before posting. It posts with its deferral.
        Initialize();

        // [Given] a converted ecom order with a free line, then given a unit price of 100 on the sales order
        AddItemLine(Lines, CreateDeferredItem(), 0, 0);
        CreateConvertedOrder(Lines, EcomSalesHeader, SalesHeader);
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.FindFirst();
        SalesLine.Validate("Unit Price", 100);
        SalesLine.Modify(true);

        // [When] the sales order is posted (ship and invoice)
        ShipAndInvoice(SalesHeader);

        // [Then] the invoice line keeps its deferral code and has a posted deferral schedule
        FindInvoiceLine(EcomSalesHeader, 100, SalesInvoiceLine);
        _Assert.AreEqual(DeferralCode(), SalesInvoiceLine."Deferral Code", 'The priced invoice line must keep its deferral code');
        _Assert.IsTrue(PostedDeferralExists(SalesInvoiceLine), 'The priced invoice line must have a posted deferral schedule');
    end;

    [Test]
    procedure NonEcomSalesOrderWithZeroAmountDeferredLineStillFails()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
    begin
        // [Scenario] A sales order that is not linked to an ecom document keeps the standard posting rule. A free line
        //            of an item with a default deferral template still stops the posting.
        Initialize();

        // [Given] a sales order without an ecom document, with a free line of an item with a default deferral template
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, _LibEcom.CreateCustomer());
        LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, CreateDeferredItem(), 1);
        SalesLine.Validate("Unit Price", 0);
        SalesLine.Modify(true);
        Commit();

        // [When] the sales order is posted (ship and invoice)
        asserterror ShipAndInvoice(SalesHeader);

        // [Then] posting stops on the missing deferral schedule
        _Assert.ExpectedError('You must create a deferral schedule');
    end;

    [Test]
    procedure FreeDeferredLineWithLineDiscountPostsWithoutDeferral()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesInvoiceLine: Record "Sales Invoice Line";
        Lines: JsonArray;
        ItemNo: Code[20];
    begin
        // [Scenario] A free ecom sales order line of an item with a default deferral template, a list price of 500
        //            and a 10% sales line discount in Business Central. The order posts and the line posts without a deferral.
        Initialize();

        // [Given] an item with a default deferral template, a list price of 500 and a 10% line discount for all customers
        ItemNo := CreateDeferredItem();
        SetListPriceAndLineDiscount(ItemNo, 500, 10);

        // [Given] a converted ecom order with prices excluding VAT and a free line of that item
        AddItemLine(Lines, ItemNo, 0, 0);
        CreateConvertedOrder(Lines, true, EcomSalesHeader, SalesHeader);
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.FindFirst();
        _Assert.AreEqual(DeferralCode(), SalesLine."Deferral Code", 'Fixture: the sales line must have the deferral code');
        _Assert.AreEqual(0, SalesLine."Unit Price", 'Fixture: the sales line must be free');
        _Assert.AreEqual(-50, SalesLine."Line Amount", 'Fixture: the line discount of 10% of 500 must leave a line amount of -50');

        // [When] the sales order is posted (ship and invoice)
        ShipAndInvoice(SalesHeader);

        // [Then] the invoice line is free, and has no deferral code and no posted deferral schedule
        FindInvoiceLine(EcomSalesHeader, 0, SalesInvoiceLine);
        _Assert.AreEqual(0, SalesInvoiceLine."Unit Price", 'The invoice line must be free');
        _Assert.AreEqual('', SalesInvoiceLine."Deferral Code", 'The free invoice line must have no deferral code');
        _Assert.IsFalse(PostedDeferralExists(SalesInvoiceLine), 'The free invoice line must have no posted deferral schedule');
        _Assert.IsFalse(DeferralScheduleExists(SalesHeader), 'No deferral schedule may be left for the sales order');
    end;

    local procedure CreateOrderWithRejectedPostingErrorWrite(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    begin
        CreateConvertedVoucherOrder(EcomSalesHeader, SalesHeader, Subs);
        Subs.RejectPostingErrorWrite(EcomSalesHeader.SystemId);
        Subs.SetSkipAutoPost(false);
        ClosePostingPeriod();
    end;

    local procedure CreateConvertedOrderFailingWithLongError(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs") LongError: Text
    begin
        CreateConvertedVoucherOrder(EcomSalesHeader, SalesHeader, Subs);
        LongError := 'MARKER-LONG ' + PadStr('', 488, 'x') + PadStr('', 300, 'y');
        Subs.FailBeforePost(EcomSalesHeader.SystemId, LongError);
        Subs.SetSkipAutoPost(false);
    end;

    local procedure CreateOrderWithFailingRecoveryStatusRefresh(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    begin
        CreateConvertedVoucherOrder(EcomSalesHeader, SalesHeader, Subs);
        Subs.FailAfterFinalize(EcomSalesHeader.SystemId);
        Subs.FailRecoveryStatusRefresh(EcomSalesHeader.SystemId);
        Subs.SetSkipAutoPost(false);
        _EcomSentrySubs.Start();
        _EcomSentrySubs.SetFailBeforeSend(true);
    end;

    local procedure Initialize()
    var
        EcomAppSetWatch: Codeunit "NPR Ecom App Set Watch";
    begin
        _LibEcom.ResetEcomSetupToDefaults();
        _TestIntegration.Reset();
        EcomAppSetWatch.ResetForTest();
        SetPostingPeriod(0D, 0D);
        _EcomSentrySubs.Start();
    end;

    local procedure CreateVoucherOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        ExternalPaymentCode: Code[50];
    begin
        _LibEcom.EnableEcomOrderConfirmation(false);
        _LibEcom.SetMaxDocProcessRetryCount(3);
        _LibPOSMasterData.CreatePartialVoucherType(VoucherType, false);
        ExternalPaymentCode := _LibEcom.CreateGatewayCapturedPaymentMapping();
        _LibEcom.InsertEcomDocumentWithVoucherLineAndPayment(_LibEcom.NextExternalNo('EPE'), VoucherType.Code, _LibEcom.CreateCustomer(), ExternalPaymentCode, 100, EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomCreateVoucherJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        Commit();
    end;

    local procedure CreateConvertedVoucherOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header"; var Subs: Codeunit "NPR Ecom Posting Test Subs")
    begin
        CreateVoucherOrder(EcomSalesHeader);
        Subs.AddTarget(EcomSalesHeader.SystemId);
        Subs.SetSkipAutoPost(true);
        BindSubscription(Subs);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Fixture: Creation Status');
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
    end;

    local procedure CreateOrderWithFailedAutoPost(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        CreateVoucherOrder(EcomSalesHeader);
        ClosePostingPeriod();
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreNotEqual('', EcomSalesHeader."Last Posting Error Message", 'Fixture: Last Posting Error Message');
    end;

    local procedure InsertCueDocument(DocumentType: Enum "NPR Ecom Sales Doc Type"; CreationStatus: Enum "NPR EcomSalesDocCrtStatus"; VirtualItemsExist: Boolean; PostingStatus: Enum "NPR EcomSalesDocPostStatus"; PostingErrorMessage: Text; BucketId: Integer): Code[20]
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Document Type" := DocumentType;
        EcomSalesHeader."External No." := _LibEcom.NextExternalNo('EPQ');
        EcomSalesHeader."Creation Status" := CreationStatus;
        EcomSalesHeader."Bucket Id" := BucketId;
        EcomSalesHeader."Virtual Items Exist" := VirtualItemsExist;
        EcomSalesHeader."Posting Status" := PostingStatus;
        EcomSalesHeader."Last Posting Error Message" := CopyStr(PostingErrorMessage, 1, MaxStrLen(EcomSalesHeader."Last Posting Error Message"));
        EcomSalesHeader.Modify();
        exit(EcomSalesHeader."External No.");
    end;

    local procedure InsertOrderFailedToPost(BucketId: Integer): Code[20]
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Created, true, EcomSalesHeader."Posting Status"::Pending, 'A posting error', BucketId));
    end;

    local procedure DocumentsTheCueIgnores(): Integer
    begin
        exit(7);
    end;

    local procedure InsertDocumentTheCueIgnores(Index: Integer; var Description: Text): Code[20]
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        case Index of
            1:
                begin
                    Description := 'an order without virtual items';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Created, false, EcomSalesHeader."Posting Status"::Pending, 'A posting error', 0));
                end;
            2:
                begin
                    Description := 'an invoiced order';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Created, true, EcomSalesHeader."Posting Status"::Invoiced, 'Invoice was posted, but a step after posting failed', 0));
                end;
            3:
                begin
                    Description := 'a partially invoiced order';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Created, true, EcomSalesHeader."Posting Status"::"Partially Invoiced", 'A posting error', 0));
                end;
            4:
                begin
                    Description := 'a return order';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::"Return Order", EcomSalesHeader."Creation Status"::Created, true, EcomSalesHeader."Posting Status"::Pending, 'A posting error', 0));
                end;
            5:
                begin
                    Description := 'an order without a posting error';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Created, true, EcomSalesHeader."Posting Status"::Pending, '', 0));
                end;
            6:
                begin
                    Description := 'an order that failed conversion';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Error, true, EcomSalesHeader."Posting Status"::Pending, 'A posting error', 0));
                end;
            7:
                begin
                    Description := 'a canceled order';
                    exit(InsertCueDocument(EcomSalesHeader."Document Type"::Order, EcomSalesHeader."Creation Status"::Canceled, true, EcomSalesHeader."Posting Status"::Pending, 'A posting error', 0));
                end;
        end;
    end;

    local procedure CountRows(var EcomSalesDocuments: TestPage "NPR Ecom Sales Documents") Rows: Integer
    begin
        if not EcomSalesDocuments.First() then
            exit;
        repeat
            Rows += 1;
        until not EcomSalesDocuments.Next();
    end;

    local procedure IsListed(var EcomSalesDocuments: TestPage "NPR Ecom Sales Documents"; ExternalNo: Code[20]): Boolean
    begin
        EcomSalesDocuments.Filter.SetFilter("External No.", ExternalNo);
        exit(EcomSalesDocuments.First());
    end;

    local procedure OrdersFailedToPostFromBackgroundTask(var Activities: TestPage "NPR Activities") TaskCount: Integer
    var
        RetailSalesCue: Record "NPR Retail Sales Cue";
        TaskParameters: Dictionary of [Text, Text];
        TaskResults: Dictionary of [Text, Text];
        ResultKey: Text;
    begin
        // The task runs in a session of its own, which sees only committed rows. The empty parameters must be passed:
        // the BC 29.1 server cannot compile the call without them, and then no test of this codeunit runs.
        Commit();
        TaskResults := Activities.RunPageBackgroundTask(Codeunit::"NPR Activities Backgrd Task", TaskParameters);
        ResultKey := Format(RetailSalesCue.FieldNo("Ecom Virt. Item Post Failures"));
        _Assert.IsTrue(TaskResults.ContainsKey(ResultKey), 'The background task of the activities page must return a count for the cue');
        Evaluate(TaskCount, TaskResults.Get(ResultKey), 9);
    end;

    local procedure DisplayedOrdersFailedToPost() Displayed: Integer
    var
        Activities: TestPage "NPR Activities";
    begin
        Activities.OpenView();
        Displayed := Activities."Ecom Virt. Item Post Failures".AsInteger();
        Activities.Close();
    end;

    local procedure CueOrdersFailedToPost(RetailSalesCue: Record "NPR Retail Sales Cue"): Integer
    begin
        if not RetailSalesCue.Get() then begin
            RetailSalesCue.Init();
            RetailSalesCue.Insert();
        end;
        RetailSalesCue.CalcFields("Ecom Virt. Item Post Failures");
        exit(RetailSalesCue."Ecom Virt. Item Post Failures");
    end;

    local procedure DeleteSalesOrderOfDocumentWithRecordedError(ApiVersionDate: Date; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
    begin
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."External No." := _LibEcom.NextExternalNo('EPX');
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader."Bucket Id" := 0;
        EcomSalesHeader."API Version Date" := ApiVersionDate;
        EcomSalesHeader."Last Posting Error Message" := 'A recorded posting error';
        EcomSalesHeader.Modify();
        SalesHeader.Init();
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."No." := EcomSalesHeader."External No.";
        SalesHeader."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        SalesHeader.Insert(false);

        SalesHeader.Delete(false);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
    end;

    local procedure CreateCreatedHeaderWithoutSalesOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        _LibEcom.CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."External No." := _LibEcom.NextExternalNo('EPN');
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader."Bucket Id" := 0;
        EcomSalesHeader."Virtual Items Exist" := true;
        EcomSalesHeader.Modify();
        Commit();
    end;

    local procedure ClosePostingPeriod()
    begin
        SetPostingPeriod(20000101D, 20000131D);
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

    local procedure LastInvoiceNo(EcomSalesHeader: Record "NPR Ecom Sales Header"): Code[20]
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        SalesInvoiceHeader.FindLast();
        exit(SalesInvoiceHeader."No.");
    end;

    local procedure SalesOrderExists(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        exit(not SalesHeader.IsEmpty());
    end;

    local procedure DeferralCode(): Code[10]
    begin
        exit('ECOMDEF');
    end;

    local procedure CreateDeferredItem(): Code[20]
    var
        DeferralTemplate: Record "Deferral Template";
        Item: Record Item;
        LibraryPOSDeferral: Codeunit "NPR Library POS Deferral";
    begin
        LibraryPOSDeferral.EnsureGlobalSetup();
        LibraryPOSDeferral.CreateDeferralTemplate(DeferralCode(), 12, DeferralTemplate);
        Item.Get(_LibEcom.CreateItem());
        Item."Default Deferral Template Code" := DeferralTemplate."Deferral Code";
        Item.Modify();
        exit(Item."No.");
    end;

    local procedure SetListPriceAndLineDiscount(ItemNo: Code[20]; ListPrice: Decimal; LineDiscountPct: Decimal)
    var
        Item: Record Item;
        PriceListHeader: Record "Price List Header";
        PriceListLine: Record "Price List Line";
        LibraryPriceCalculation: Codeunit "Library - Price Calculation";
    begin
        Item.Get(ItemNo);
        Item.Validate("Unit Price", ListPrice);
        Item.Modify(true);

        LibraryPriceCalculation.CreatePriceHeader(PriceListHeader, Enum::"Price Type"::Sale, Enum::"Price Source Type"::"All Customers", '');
        LibraryPriceCalculation.CreatePriceListLine(PriceListLine, PriceListHeader, Enum::"Price Amount Type"::Discount, Enum::"Price Asset Type"::Item, ItemNo);
        PriceListLine."Line Discount %" := LineDiscountPct;
        PriceListLine.Status := PriceListLine.Status::Active;
        PriceListLine.Modify();
        PriceListHeader.Status := PriceListHeader.Status::Active;
        PriceListHeader.Modify();
    end;

    local procedure AddItemLine(var Lines: JsonArray; ItemNo: Code[20]; UnitPrice: Decimal; LineAmount: Decimal)
    var
        Line: JsonObject;
    begin
        Line.Add('type', 'item');
        Line.Add('no', ItemNo);
        Line.Add('quantity', 1);
        Line.Add('unitPrice', UnitPrice);
        Line.Add('vatPercent', 0);
        Line.Add('lineAmount', LineAmount);
        Lines.Add(Line);
    end;

    local procedure CreateConvertedOrder(Lines: JsonArray; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header")
    begin
        CreateConvertedOrder(Lines, false, EcomSalesHeader, SalesHeader);
    end;

    local procedure CreateConvertedOrder(Lines: JsonArray; PricesExcludingVat: Boolean; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header")
    var
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
        Body: JsonObject;
        ExternalNo: Code[20];
    begin
        ExternalNo := _LibEcom.NextExternalNo('EZD');
        Body := _LibEcom.BuildEcomDocumentBody(ExternalNo, 'order', _LibEcom.CreateCustomer());
        Body.Add('pricesExcludingVat', PricesExcludingVat);
        Body.Add('salesDocumentLines', Lines);
        _LibEcom.SubmitEcomDocumentBody(Body, ExternalNo, EcomSalesHeader);
        Commit();
        EcomSalesDocProcess.SetShowError(true);
        EcomSalesDocProcess.Run(EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
    end;

    local procedure ShipAndInvoice(var SalesHeader: Record "Sales Header")
    begin
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        Codeunit.Run(Codeunit::"Sales-Post", SalesHeader);
    end;

    local procedure FindInvoiceLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; LineAmount: Decimal; var SalesInvoiceLine: Record "Sales Invoice Line")
    begin
        SalesInvoiceLine.SetRange("Document No.", LastInvoiceNo(EcomSalesHeader));
        SalesInvoiceLine.SetRange(Type, SalesInvoiceLine.Type::Item);
        SalesInvoiceLine.SetRange("Line Amount", LineAmount);
        SalesInvoiceLine.FindFirst();
    end;

    local procedure PostedDeferralExists(SalesInvoiceLine: Record "Sales Invoice Line"): Boolean
    var
        PostedDeferralHeader: Record "Posted Deferral Header";
    begin
        PostedDeferralHeader.SetRange("Deferral Doc. Type", PostedDeferralHeader."Deferral Doc. Type"::Sales);
        PostedDeferralHeader.SetRange("Document No.", SalesInvoiceLine."Document No.");
        PostedDeferralHeader.SetRange("Line No.", SalesInvoiceLine."Line No.");
        exit(not PostedDeferralHeader.IsEmpty());
    end;

    local procedure DeferralScheduleExists(SalesHeader: Record "Sales Header"): Boolean
    var
        DeferralHeader: Record "Deferral Header";
    begin
        DeferralHeader.SetRange("Deferral Doc. Type", DeferralHeader."Deferral Doc. Type"::Sales);
        DeferralHeader.SetRange("Document Type", SalesHeader."Document Type".AsInteger());
        DeferralHeader.SetRange("Document No.", SalesHeader."No.");
        exit(not DeferralHeader.IsEmpty());
    end;
}
