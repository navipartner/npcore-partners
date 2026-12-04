codeunit 6184667 "NPR Ecom Posting Result Write"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Header";
    InherentEntitlements = X;
    InherentPermissions = X;
    Permissions = tabledata "Sales Invoice Header" = r,
                  tabledata "Sales Cr.Memo Header" = r;

    var
        _SalesHeader: Record "Sales Header";
        _Message: Text;
        _FollowUp: Boolean;
        _RefreshPostingStatus: Boolean;

    trigger OnRun()
    begin
        if _RefreshPostingStatus then
            RefreshPostingStatus(Rec)
        else
            WriteMessage(Rec);

        Commit();
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'RM')]
    local procedure WriteMessage(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        NewMessage: Text[500];
    begin
        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        EcomSalesHeader.Get(EcomSalesHeader.RecordId);

        if _FollowUp then
            NewMessage := CopyStr(FollowUpMessage(), 1, MaxStrLen(NewMessage))
        else
            NewMessage := CopyStr(_Message, 1, MaxStrLen(NewMessage));
        if EcomSalesHeader."Last Posting Error Message" <> NewMessage then begin
            EcomSalesHeader."Last Posting Error Message" := NewMessage;
            EcomSalesHeader.Modify();
        end;
    end;

    // A status that already matches is left alone, so the update and its webhook do not run twice.
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'R')]
    local procedure RefreshPostingStatus(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomSalesDocImpl: Codeunit "NPR Ecom Sales Doc Impl";
    begin
        EcomSalesHeader.Get(EcomSalesHeader.RecordId);
        if EcomSalesHeader."Posting Status" = PostedPostingStatus() then
            exit;
        EcomSalesDocImplV2.UpdateSaleDocumentPostingStatusFromSalesHeader(_SalesHeader, true);
        EcomSalesDocImpl.UpdateSaleDocumentPostingStatusFromSalesHeader(_SalesHeader, true);
    end;

    local procedure PostedPostingStatus(): Enum "NPR EcomSalesDocPostStatus"
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.ReadIsolation := IsolationLevel::ReadCommitted;
        SalesLine.SetRange("Document Type", _SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", _SalesHeader."No.");
        if SalesLine.IsEmpty() then
            exit(Enum::"NPR EcomSalesDocPostStatus"::Invoiced);
        exit(Enum::"NPR EcomSalesDocPostStatus"::"Partially Invoiced");
    end;

    internal procedure SetValues(Message: Text; FollowUp: Boolean; SalesHeader: Record "Sales Header")
    begin
        _Message := Message;
        _FollowUp := FollowUp;
        _SalesHeader := SalesHeader;
    end;

    internal procedure SetRefreshPostingStatus(SalesHeader: Record "Sales Header")
    begin
        _RefreshPostingStatus := true;
        _SalesHeader := SalesHeader;
    end;

    local procedure FollowUpMessage(): Text
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        EcomPostingHooks: Codeunit "NPR Ecom Posting Hooks";
        PostedDocumentNo: Code[20];
        AfterPostFailedLbl: Label 'Invoice %1 is posted for this order. The posting attempt failed. %2', Comment = '%1 = posted sales invoice no., %2 = error message';
        AfterPostCrMemoFailedLbl: Label 'Credit memo %1 is posted for this return order. The posting attempt failed. %2', Comment = '%1 = posted sales credit memo no., %2 = error message';
    begin
        if EcomPostingHooks.GetPostedDocumentNo(_SalesHeader, PostedDocumentNo) then;
        if _SalesHeader."Document Type" = _SalesHeader."Document Type"::"Return Order" then begin
            SalesCrMemoHeader.SetCurrentKey("NPR Inc Ecom Sale Id");
            SalesCrMemoHeader.SetRange("NPR Inc Ecom Sale Id", _SalesHeader."NPR Inc Ecom Sale Id");
            SalesCrMemoHeader.SetLoadFields("No.");
            if PostedDocumentNo <> '' then
                SalesCrMemoHeader.SetRange("No.", PostedDocumentNo);
            if not SalesCrMemoHeader.FindLast() then
                if PostedDocumentNo <> '' then begin
                    SalesCrMemoHeader.SetRange("No.");
                    if SalesCrMemoHeader.FindLast() then;
                end;
            exit(StrSubstNo(AfterPostCrMemoFailedLbl, SalesCrMemoHeader."No.", _Message));
        end;
        SalesInvoiceHeader.SetCurrentKey("NPR Inc Ecom Sale Id");
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", _SalesHeader."NPR Inc Ecom Sale Id");
        SalesInvoiceHeader.SetLoadFields("No.");
        if PostedDocumentNo <> '' then
            SalesInvoiceHeader.SetRange("No.", PostedDocumentNo);
        if not SalesInvoiceHeader.FindLast() then
            if PostedDocumentNo <> '' then begin
                SalesInvoiceHeader.SetRange("No.");
                if SalesInvoiceHeader.FindLast() then;
            end;
        exit(StrSubstNo(AfterPostFailedLbl, SalesInvoiceHeader."No.", _Message));
    end;
}
