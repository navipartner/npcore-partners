#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
page 6185129 "NPR Spfy Event Log FactBox"
{
    Extensible = false;
    Caption = 'Details';
    PageType = CardPart;
    SourceTable = "NPR Spfy Event Log Entry";
    Editable = false;
    ApplicationArea = NPRShopifyEcommerce;
    RefreshOnActivate = true;

    layout
    {
        area(Content)
        {
            usercontrol(Panel; "NPR Spfy Details Panel")
            {
                ApplicationArea = NPRShopifyEcommerce;

                trigger ControlReady()
                var
                    LabelsText: Text;
                begin
                    _SpfyEventLogDetails.BuildLabels().WriteTo(LabelsText);
                    CurrPage.Panel.SetLabels(LabelsText);
                    _ControlReady := true;
                    _PushedInGetRecord := false;
                    PushDetails();
                end;

                trigger RetryClicked()
                begin
                    RetryNow();
                end;

                trigger ShowErrorClicked()
                begin
                    if Rec."Last Error Message" <> '' then
                        Message('%1', Rec."Last Error Message");
                end;

                trigger ExternalNoClicked()
                begin
                    ShowExternalDocument();
                end;

                trigger OrderHistoryClicked()
                var
                    SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
                begin
                    SpfyEventLogMgt.ShowOrderHistory(Rec);
                end;
            }
        }
    }

    var
        _SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        _ControlReady: Boolean;
        _PushedInGetRecord: Boolean;
        _PushedEntryNo: BigInteger;

    //  Both triggers: on a row change the part re-reads the record and fires OnAfterGetRecord, but OnAfterGetCurrRecord is not reliably raised for a FactBox.
    //  When OnAfterGetCurrRecord does follow for the row just pushed, it skips the second push.
    trigger OnAfterGetRecord()
    begin
        _PushedInGetRecord := PushDetails();
        if _PushedInGetRecord then
            _PushedEntryNo := Rec."Entry No.";
    end;

    trigger OnAfterGetCurrRecord()
    begin
        if not (_PushedInGetRecord and (_PushedEntryNo = Rec."Entry No.")) then
            PushDetails();
        _PushedInGetRecord := false;
    end;

    local procedure PushDetails(): Boolean
    var
        DetailsText: Text;
    begin
        if not _ControlReady then
            exit(false);
        if Rec."Entry No." = 0 then begin
            CurrPage.Panel.Clear();
            exit(false);
        end;

        _SpfyEventLogDetails.BuildDetails(Rec).WriteTo(DetailsText);
        CurrPage.Panel.SetDetails(DetailsText);
        exit(true);
    end;

    local procedure RetryNow()
    var
        EntriesToProcess: Record "NPR Spfy Event Log Entry";
        SelectedEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
    begin
        SelectedEntry.SetRange("Entry No.", Rec."Entry No.");
        SpfyEventLogMgt.ExpandSelectionToSiblings(SelectedEntry, EntriesToProcess);
        SpfyEventLogMgt.ProcessAndReport(EntriesToProcess);

        if Rec.Get(Rec."Entry No.") then;
        CurrPage.Update(false);
        PushDetails();
    end;

    local procedure ShowExternalDocument()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        NotFoundMsg: Label 'Ecommerce document %1 was not found.', Comment = '%1 = External No.';
        ReturnOrderNotFoundMsg: Label '%1 %2 was not found.', Comment = '%1 = Return Order document type caption, %2 = Return Order No.';
        NoCreditDocumentMsg: Label 'No credit document exists for this %1.', Comment = '%1 = the entry''s Document Type, e.g. Refund or Return Order';
    begin
        if Rec.IsRefundEngineEntry() then begin
            if (Rec."Return Order No." <> '') and SalesHeader.Get(SalesHeader."Document Type"::"Return Order", Rec."Return Order No.") then begin
                Page.Run(Page::"Sales Return Order", SalesHeader);
                exit;
            end;
            // Posting deletes the Return Order, so a posted return opens its credit memo or return receipt.
            if OpenPostedReturnDocument() then
                exit;
            // A draft the other path built carries the stamps without the entry naming it.
            if SpfyRefundMgt.FindDraftForReturn(Rec."Store Code", Rec.RefundSourceDocType(), Rec."Shopify ID", SalesHeader) then begin
                Page.Run(Page::"Sales Return Order", SalesHeader);
                exit;
            end;
            // The refund engine builds no Ecommerce document, so there is nothing else to open.
            if Rec."Return Order No." <> '' then
                Message(ReturnOrderNotFoundMsg, Format(SalesHeader."Document Type"::"Return Order"), Rec."Return Order No.")
            else
                Message(NoCreditDocumentMsg, Format(Rec."Document Type"));
            exit;
        end;
        if not SpfyEventLogDocProcessr.GetCreatedEcommerceDoc(Rec, EcomSalesHeader) then begin
            Message(NotFoundMsg, Rec."Shopify ID");
            exit;
        end;
        Page.Run(Page::"NPR Ecom Sales Document", EcomSalesHeader);
    end;

    local procedure OpenPostedReturnDocument(): Boolean
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        ReturnReceiptHeader: Record "Return Receipt Header";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        PostedDocNo: Code[20];
        IsCreditMemo: Boolean;
    begin
        if not SpfyRefundMgt.FindPostedDocumentForReturn(Rec."Store Code", Rec.RefundSourceDocType(), Rec."Shopify ID", PostedDocNo, IsCreditMemo) then
            exit(false);
        if IsCreditMemo then begin
            if not SalesCrMemoHeader.Get(PostedDocNo) then
                exit(false);
            Page.Run(Page::"Posted Sales Credit Memo", SalesCrMemoHeader);
            exit(true);
        end;
        if not ReturnReceiptHeader.Get(PostedDocNo) then
            exit(false);
        Page.Run(Page::"Posted Return Receipt", ReturnReceiptHeader);
        exit(true);
    end;
}
#endif
