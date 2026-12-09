#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248657 "NPR Ecom Sales Doc Post"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Header";

    var
        _ErrorText: Text;
        _ErrorCode: Text;
        _ErrorCallStack: Text;
        _SalesOrderNotFound: Boolean;
        _SalesPostFailed: Boolean;

    trigger OnRun()
    begin
        PostSalesOrder(Rec);
    end;

    /// <summary>
    /// The legacy "Spfy Auto-Fulfill" setting is no longer relevant in the ecommerce flow.
    /// Virtual items are already provisioned and are always posted immediately once payment is captured,
    /// so there is no longer a meaningful per-voucher-type opt-in.
    /// </summary>
    local procedure SalesOrderPrepareVirtualItemsForPosting(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SalesLine: Record "Sales Line";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
    begin
        if SalesHeader."Document Type" <> SalesHeader."Document Type"::Order then
            exit;

        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.FilterGroup(-1); // Virtual item subtype or attraction wallet
        EcomVirtualItemMgt.SetVirtualItemSubtypeFilter(EcomSalesLine);
        EcomSalesLine.SetRange("Is Attraction Wallet", true);
        EcomSalesLine.FilterGroup(0);
        if not EcomSalesLine.FindSet() then
            exit;

        repeat
            SalesLine.Reset();
            SalesLine.SetRange("Document Type", SalesHeader."Document Type");
            SalesLine.SetRange("Document No.", SalesHeader."No.");
            SalesLine.SetRange("NPR Inc Ecom Sales Line Id", EcomSalesLine.SystemId);
            if SalesLine.FindFirst() then begin
                SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity");
                SalesLine.Modify(true);
            end
        until EcomSalesLine.Next() = 0;
    end;

    local procedure ResetPostingQuantityOnSalesOrders(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.Reset();
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange("NPR Loyalty Discount", false);
        SalesLine.SetFilter(Quantity, '<>%1', 0);
        if SalesLine.FindSet() then
            repeat
                SalesLine.Validate("Qty. to Ship", 0);
                SalesLine.Validate("Qty. to Invoice", 0);
                SalesLine.Modify(true);
            until SalesLine.Next() = 0;
    end;

    local procedure PostSalesOrder(var SalesHeader: Record "Sales Header") Success: Boolean
    var
        SalesPost: Codeunit "Sales-Post";
        SalesPostLineGuard: Codeunit "NPR Sales Post Line Guard";
    begin
        if SalesHeader."Document Type" <> SalesHeader."Document Type"::Order then
            exit;

        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesPostLineGuard.RememberPreparedLines(SalesHeader);
        BindSubscription(SalesPostLineGuard);
        Commit();
        Clear(SalesPost);
        Success := SalesPost.Run(SalesHeader);
        UnbindSubscription(SalesPostLineGuard);
        // Read the last error only after a failed run: a successful post can leave a stale last error behind.
        if not Success then begin
            _SalesPostFailed := true;
            _ErrorText := GetLastErrorText();
            _ErrorCode := GetLastErrorCode();
            _ErrorCallStack := GetLastErrorCallStack();
        end;
    end;

    local procedure PostSalesOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header") Success: Boolean
    var
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
    begin
        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        EcomSalesHeader.Get(EcomSalesHeader.RecordId);

        if not EcomSalesHeader."Virtual Items Exist" then
            exit;

        if EcomSalesHeader."Document Type" <> EcomSalesHeader."Document Type"::Order then
            exit;

        SalesHeader.Reset();
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        SalesHeader.ReadIsolation := SalesHeader.ReadIsolation::UpdLock;
        if not SalesHeader.FindFirst() then begin
            _SalesOrderNotFound := true;
            exit;
        end;

        if EcomPostingResult.CountPostedDocuments(SalesHeader) <> 0 then
            exit;

        ResetPostingQuantityOnSalesOrders(SalesHeader);
        SalesOrderPrepareVirtualItemsForPosting(EcomSalesHeader, SalesHeader);
        EcomSalesDocImplEvents.OnBeforePostEcomSalesDoc_AfterPrepareVirtualItemsForPosting(EcomSalesHeader, SalesHeader);
        PostSalesOrder(SalesHeader);

        Success := true;
    end;

    // The Run result, not the error text: Error('') leaves the text empty.
    internal procedure GetResult(var ErrorText: Text; var ErrorCode: Text; var ErrorCallStack: Text; var SalesOrderNotFound: Boolean; var SalesPostFailed: Boolean)
    begin
        SalesPostFailed := _SalesPostFailed;
        ErrorText := _ErrorText;
        ErrorCode := _ErrorCode;
        ErrorCallStack := _ErrorCallStack;
        SalesOrderNotFound := _SalesOrderNotFound;
    end;
}
#endif