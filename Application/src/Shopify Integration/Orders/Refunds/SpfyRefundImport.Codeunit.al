codeunit 6184585 "NPR Spfy Refund Import"
{
    Access = Internal;

    var
        _SpfyRefundAPI: Codeunit "NPR Spfy Refund API";
        _Builder: Codeunit "NPR Spfy Refund Doc. Builder";
        _SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        _LeftoverDraftMsg: Label '%1 %2 was made for it earlier and is left unposted. Delete it, so that it is not posted by hand.', Comment = '%1 = Sales Header document type (Return Order), %2 = document no.';

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _SpfyRefundAPI.SetGraphQLClient(GraphQLClient);
    end;

    /// <summary>
    /// See the builder's SetOrderImportFinished.
    /// </summary>
    internal procedure SetOrderImportFinished(Finished: Boolean)
    begin
        _Builder.SetOrderImportFinished(Finished);
    end;

    /// <summary>
    /// Imports the Shopify return or refund the buffer names and says in its Outcome what happened. The buffer travels by var and need not be inserted: nothing here modifies it in the database, the caller reads the results from the variable. Never commits or posts, so the caller records the draft in the same transaction.
    /// </summary>
    internal procedure Import(var TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var SalesHeader: Record "Sales Header")
    var
        ShopifyStore: Record "NPR Spfy Store";
        Settlement: Record "NPR Spfy Refund Settlement";
        TempReturnBuffer: Record "NPR Spfy Refund Buffer" temporary;
        TempLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary;
        TempOtherLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary;
        TempRefundTxnBuffer: Record "NPR Spfy Refund Txn Buffer" temporary;
        BuildOutcome: Enum "NPR Spfy Refund Build Outcome";
        OutcomeMessage: Text;
        AppliedAmount: Decimal;
        UsedLocationFallback: Boolean;
        NothingToCredit: Boolean;
        // Locked: the Sentry filter matches the English text.
        StoreMissingErr: Label 'Shopify refund import for store %1 and Shopify id %2 references a Shopify store that does not exist. This is a programming bug.', Locked = true;
    begin
        TempImportBuffer.Outcome := TempImportBuffer.Outcome::" ";
        TempImportBuffer."Outcome Message" := '';
        TempImportBuffer."Posted Doc. No." := '';
        TempImportBuffer."Location Fallback Used" := false;
        TempImportBuffer."Detail Derived" := false;
        // An output like the buffer's: a number left in it from an earlier import would name a document this one never touched.
        Clear(SalesHeader);

        if CloseIfDone(TempImportBuffer, SalesHeader) then
            exit;

        if not ShopifyStore.Get(TempImportBuffer."Shopify Store Code") then
            Error(StoreMissingErr, TempImportBuffer."Shopify Store Code", TempImportBuffer."Source Doc. ID");

        if TempImportBuffer."Sales Header Doc. No." <> '' then
            if SalesHeader.Get(SalesHeader."Document Type"::"Return Order", TempImportBuffer."Sales Header Doc. No.") then begin
                if Settlement.FindForSalesHeader(SalesHeader) then
                    AppliedAmount := Settlement."Applied Amount";
                // Our own draft may have been edited since it was built: with what it settles on an open invoice, it must still cover what Shopify refunded.
                _Builder.VerifyDocumentCoversRefund(SalesHeader, ShopifyStore, BufferCaption(TempImportBuffer), PaymentLinesTotal(SalesHeader, BufferCaption(TempImportBuffer), AppliedAmount) + AppliedAmount);
                _Builder.CheckAppliedInvoiceStillOpen(SalesHeader, BufferCaption(TempImportBuffer), AppliedAmount);
                SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Draft Reused", '');
                exit;
            end;

        if _SpfyRefundMgt.FindDraftForReturn(TempImportBuffer."Shopify Store Code", TempImportBuffer."Source Doc. Type", TempImportBuffer."Source Doc. ID", SalesHeader) then begin
            // A draft the other engine built must pass the same checks as ours before posting.
            FetchDetail(TempImportBuffer, TempReturnBuffer, TempLineBuffer, TempOtherLineBuffer, TempRefundTxnBuffer);
            NothingToCredit := _Builder.OrderCreatedByPOS(TempReturnBuffer, OutcomeMessage);
            if not NothingToCredit then
                NothingToCredit := _Builder.RefundBelongsToReturn(ShopifyStore, TempReturnBuffer, OutcomeMessage);
            if NothingToCredit then begin
                OutcomeMessage += ' ' + StrSubstNo(_LeftoverDraftMsg, SalesHeader."Document Type", SalesHeader."No.");
                DeriveFromDetail(TempImportBuffer, TempReturnBuffer, TempLineBuffer);
                SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Nothing to Credit", OutcomeMessage);
                exit;
            end;
            if _Builder.RefundMayJoinOpenReturn(TempReturnBuffer, OutcomeMessage) then begin
                SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::Waiting, OutcomeMessage);
                exit;
            end;
            _Builder.CheckSourceIsImportable(TempReturnBuffer);
            if TempReturnBuffer."Source Type" = TempReturnBuffer."Source Type"::Return then
                _Builder.CheckRefundsNotCreditedOnTheirOwn(TempImportBuffer."Shopify Store Code", _SpfyRefundAPI.DocumentCaption(TempReturnBuffer."Source Type", TempReturnBuffer."Return Name", TempReturnBuffer."Return Id"), TempRefundTxnBuffer);
            if _Builder.RefundStillPending(TempReturnBuffer, OutcomeMessage) then begin
                SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::Waiting, OutcomeMessage);
                exit;
            end;
            if TempReturnBuffer."Source Type" = TempReturnBuffer."Source Type"::Return then
                if _Builder.ReturnWaitsForInvoice(TempImportBuffer."Shopify Store Code", _SpfyRefundAPI.DocumentCaption(TempReturnBuffer."Source Type", TempReturnBuffer."Return Name", TempReturnBuffer."Return Id"), TempReturnBuffer, TempLineBuffer, OutcomeMessage) then begin
                    SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::Waiting, OutcomeMessage);
                    exit;
                end;
            _Builder.VerifyDocumentCoversRefund(SalesHeader, ShopifyStore, _SpfyRefundAPI.DocumentCaption(TempReturnBuffer."Source Type", TempReturnBuffer."Return Name", TempReturnBuffer."Return Id"), _Builder.RefundTotal(TempRefundTxnBuffer));
            _Builder.StampRefundDateOnPaymentLines(SalesHeader, TempRefundTxnBuffer);
            _Builder.SetQuantitiesToPost(SalesHeader);
            // Settlement is ours, as in the builder. A draft the shared builder made keeps what its settlement row applies; one without a row (the old Ecommerce engine's) applies nothing.
            AppliedAmount := 0;
            if Settlement.FindForSalesHeader(SalesHeader) then
                AppliedAmount := Settlement."Applied Amount";
            if SalesHeader."Payment Method Code" <> '' then begin
                SalesHeader.Validate("Payment Method Code", '');
                SalesHeader.Modify(true);
            end;
            TempImportBuffer."Sales Header Doc. No." := SalesHeader."No.";
            DeriveFromDetail(TempImportBuffer, TempReturnBuffer, TempLineBuffer);
            _Builder.WriteSettlement(ShopifyStore.Code, SalesHeader, TempReturnBuffer, TempRefundTxnBuffer, AppliedAmount);
            SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Draft Adopted", '');
            exit;
        end;

        // No Shopify call while the return or refund has to wait: a waiting one is looked at on every run.
        if MustWait(TempImportBuffer, OutcomeMessage) then begin
            SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::Waiting, OutcomeMessage);
            exit;
        end;
        FetchDetail(TempImportBuffer, TempReturnBuffer, TempLineBuffer, TempOtherLineBuffer, TempRefundTxnBuffer);
        BuildOutcome := _Builder.BuildReturnOrder(ShopifyStore, TempReturnBuffer, TempLineBuffer, TempOtherLineBuffer, TempRefundTxnBuffer, SalesHeader, UsedLocationFallback, OutcomeMessage);
        DeriveFromDetail(TempImportBuffer, TempReturnBuffer, TempLineBuffer);
        case BuildOutcome of
            BuildOutcome::Built:
                begin
                    TempImportBuffer."Sales Header Doc. No." := SalesHeader."No.";
                    TempImportBuffer."Location Fallback Used" := UsedLocationFallback;
                    SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Draft Built", '');
                end;
            BuildOutcome::Waiting:
                SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::Waiting, OutcomeMessage);
            BuildOutcome::"Nothing to Credit":
                SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Nothing to Credit", OutcomeMessage);
        end;
    end;

    /// <summary>
    /// Decides the outcome when the return or refund is already done: a posted credit memo first, then one closed by hand on either path, which must not be credited again. A draft left for a closed one is named, not posted. Makes no Shopify request; the caller reads the result from the buffer's Outcome.
    /// </summary>
    internal procedure CloseIfDone(var TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var SalesHeader: Record "Sales Header"): Boolean
    var
        ReturnReceiptHeader: Record "Return Receipt Header";
        ClosedNote: Text;
        PostedDocNo: Code[20];
        PostedDocFound: Boolean;
        IsCreditMemo: Boolean;
        SettleByHandHint: Label 'Settle the refund by hand and %1.', Comment = '%1 = how to close it by hand on the active import';
    begin
        PostedDocFound := _SpfyRefundMgt.FindPostedDocumentForReturn(TempImportBuffer."Shopify Store Code", TempImportBuffer."Source Doc. Type", TempImportBuffer."Source Doc. ID", PostedDocNo, IsCreditMemo);
        if PostedDocFound and IsCreditMemo then begin
            TempImportBuffer."Posted Doc. No." := PostedDocNo;
            SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Already Posted", '');
            exit(true);
        end;

        // A return receipt invoiced outside the import is what the user is told to settle and close by hand, so a closed one ends here, before the receipt is raised.
        if _SpfyRefundMgt.ClosedByHand(TempImportBuffer."Shopify Store Code", TempImportBuffer."Source Doc. Type", TempImportBuffer."Source Doc. ID", BufferCaption(TempImportBuffer), ClosedNote) then begin
            if FindLeftoverDraft(TempImportBuffer, SalesHeader) then
                ClosedNote += ' ' + StrSubstNo(_LeftoverDraftMsg, SalesHeader."Document Type", SalesHeader."No.");
            SetOutcome(TempImportBuffer, TempImportBuffer.Outcome::"Nothing to Credit", ClosedNote);
            exit(true);
        end;

        if PostedDocFound then begin
            ReturnReceiptHeader.Get(PostedDocNo);
            _SpfyRefundMgt.ErrorReceivedNotInvoiced(BufferCaption(TempImportBuffer), ReturnReceiptHeader, StrSubstNo(SettleByHandHint, _SpfyRefundMgt.CloseByHandAction()));
        end;
        exit(false);
    end;

    /// <summary>
    /// Posts a draft the caller has committed: receive and invoice, after its own commit so a posting failure keeps the draft.
    /// </summary>
    internal procedure PostDraft(var SalesHeader: Record "Sales Header")
    var
        SalesPost: Codeunit "Sales-Post";
    begin
        _Builder.SetQuantitiesToPost(SalesHeader);
        SalesHeader.Receive := true;
        SalesHeader.Invoice := true;
        Commit();
        Clear(SalesPost);
        SalesPost.Run(SalesHeader);
    end;

    /// <summary>
    /// The draft the row or entry names, else one stamped with the return or refund.
    /// </summary>
    local procedure FindLeftoverDraft(TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var SalesHeader: Record "Sales Header"): Boolean
    begin
        if TempImportBuffer."Sales Header Doc. No." <> '' then
            if SalesHeader.Get(SalesHeader."Document Type"::"Return Order", TempImportBuffer."Sales Header Doc. No.") then
                exit(true);
        exit(_SpfyRefundMgt.FindDraftForReturn(TempImportBuffer."Shopify Store Code", TempImportBuffer."Source Doc. Type", TempImportBuffer."Source Doc. ID", SalesHeader));
    end;

    /// <summary>
    /// A refund waits while its order's Sales Order has something left to ship or invoice; any return or refund waits while another draft settles an unpaid invoice of its order. The builder checks again under lock.
    /// </summary>
    local procedure MustWait(TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var WaitingMessage: Text): Boolean
    begin
        if TempImportBuffer."Source Doc. Type" = TempImportBuffer."Source Doc. Type"::Refund then
            if _Builder.OrderStillOpen(TempImportBuffer."Shopify Store Code", TempImportBuffer."Order Id", TempImportBuffer."Order No.", WaitingMessage) then
                exit(true);
        exit(_Builder.OtherDraftSettlesOrderInvoice(TempImportBuffer."Shopify Store Code", TempImportBuffer."Order Id", TempImportBuffer."Source Doc. Type", TempImportBuffer."Source Doc. ID", BufferCaption(TempImportBuffer), false, WaitingMessage));
    end;

    local procedure SetOutcome(var TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; Outcome: Enum "NPR Spfy Refund Import Outcome"; OutcomeMessage: Text)
    begin
        TempImportBuffer.Outcome := Outcome;
        TempImportBuffer."Outcome Message" := CopyStr(OutcomeMessage, 1, MaxStrLen(TempImportBuffer."Outcome Message"));
    end;

    local procedure FetchDetail(TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var TempReturnBuffer: Record "NPR Spfy Refund Buffer" temporary; var TempLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary; var TempOtherLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary; var TempRefundTxnBuffer: Record "NPR Spfy Refund Txn Buffer" temporary)
    var
        RefundId: Text[30];
    begin
        TempOtherLineBuffer.Reset();
        TempOtherLineBuffer.DeleteAll();
        if TempImportBuffer."Source Doc. Type" = TempImportBuffer."Source Doc. Type"::Refund then begin
            RefundId := TempImportBuffer."Source Doc. ID";
            _SpfyRefundAPI.GetRefundDetail(TempImportBuffer."Shopify Store Code", RefundId, TempReturnBuffer, TempLineBuffer, TempRefundTxnBuffer);
            // One request per other refund of the order, so only when the builder will use them.
            if _Builder.NeedsOtherRefunds(TempImportBuffer."Shopify Store Code", TempReturnBuffer, TempLineBuffer) then
                _SpfyRefundAPI.GetOtherRefundLines(TempImportBuffer."Shopify Store Code", RefundId, TempReturnBuffer, TempOtherLineBuffer);
        end else
            _SpfyRefundAPI.GetReturnDetail(TempImportBuffer."Shopify Store Code", TempImportBuffer."Source Doc. ID", TempReturnBuffer, TempLineBuffer, TempRefundTxnBuffer);
        TempReturnBuffer.Get(TempImportBuffer."Source Doc. ID");
    end;

    local procedure BufferCaption(TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary): Text[50]
    begin
        exit(_SpfyRefundAPI.DocumentCaption(TempImportBuffer."Source Doc. Type", TempImportBuffer."Source Doc. Name", TempImportBuffer."Source Doc. ID"));
    end;

    local procedure DeriveFromDetail(var TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var TempReturnBuffer: Record "NPR Spfy Refund Buffer" temporary; var TempLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary)
    begin
        TempImportBuffer."Source Doc. Name" := TempReturnBuffer."Return Name";
        TempImportBuffer."Order No." := CopyStr(TempReturnBuffer."Order Name", 1, MaxStrLen(TempImportBuffer."Order No."));
        TempImportBuffer."Order Closed At" := TempReturnBuffer."Order Closed At";
        TempImportBuffer."Order Cancelled" := TempReturnBuffer."Order Cancelled";
        TempLineBuffer.Reset();
        TempLineBuffer.SetRange("Not Restocked", true);
        TempImportBuffer."Not Restocked" := not TempLineBuffer.IsEmpty();
        TempLineBuffer.Reset();
        TempImportBuffer."Detail Derived" := true;
    end;

    /// <summary>
    /// What a draft's own payment lines pay out, so a reused draft is checked without another Shopify call; a draft that settles an open invoice in full has none.
    /// </summary>
    local procedure PaymentLinesTotal(SalesHeader: Record "Sales Header"; ReturnName: Text[50]; AppliedAmount: Decimal): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
        DraftPaymentsMissingErr: Label '%1 %2 of Shopify %3 no longer carries the payment lines the import created, so it cannot be checked against the refund. Discard the draft and retry.', Comment = '%1 = document type, e.g. Return Order, %2 = Return Order no., %3 = Shopify document caption';
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.CalcSums(Amount);
        if (PaymentLine.Amount = 0) and (AppliedAmount = 0) then
            Error(DraftPaymentsMissingErr, Format(SalesHeader."Document Type"), SalesHeader."No.", ReturnName);
        exit(PaymentLine.Amount);
    end;
}
