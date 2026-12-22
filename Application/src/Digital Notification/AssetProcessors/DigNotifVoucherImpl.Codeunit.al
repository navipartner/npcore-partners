#if not (BC17 or BC18 or BC19 or BC20 or BC21)
codeunit 6248199 "NPR DigNotif Voucher Impl" implements "NPR IDigNotifAssetProcessor"
{
    Access = Internal;

    procedure ProcessAsset(var TempHeaderBuffer: Record "NPR Digital Doc. Header Buffer" temporary; var TempLineBuffer: Record "NPR Digital Doc. Line Buffer" temporary; var Context: Codeunit "NPR DigNotif Manifest Context")
    var
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
        EcomSalesVoucherLink: Record "NPR Ecom Sales Voucher Link";
        NpRvVoucher: Record "NPR NpRv Voucher";
        DigitalNotifSetup: Record "NPR Digital Notification Setup";
    begin
        DigitalNotifSetup := Context.Setup();
        if DigitalNotifSetup."Exclude Vouchers From Manifest" then
            exit;

        if TempHeaderBuffer."Document Type" = TempHeaderBuffer."Document Type"::"Ecom Sales Document" then begin
            EcomSalesVoucherLink.SetCurrentKey("Source System Id", "Source Line System Id");
            EcomSalesVoucherLink.SetRange("Source System Id", TempHeaderBuffer."Source Document Id");
            EcomSalesVoucherLink.SetRange("Source Line System Id", TempLineBuffer."Source Line System Id");
            EcomSalesVoucherLink.SetRange("Voucher State", EcomSalesVoucherLink."Voucher State"::Active);
            if EcomSalesVoucherLink.FindSet() then begin
                repeat
                    if NpRvVoucher.GetBySystemId(EcomSalesVoucherLink."Voucher System Id") then
                        AddVoucherToManifest(NpRvVoucher, EcomSalesVoucherLink."Reference No.", Context);
                until EcomSalesVoucherLink.Next() = 0;
                exit;
            end;
            // Legacy fallback for ecom docs created before the link table existed.
            // Active-only by design — archived legacy vouchers are intentionally skipped from the manifest.
            NpRvVoucher.SetLoadFields("Voucher Type", SystemId, "Reference No.");
            if NpRvVoucher.Get(TempLineBuffer."No.") then
                AddVoucherToManifest(NpRvVoucher, NpRvVoucher."Reference No.", Context);
            exit;
        end;

        // Invoice: find vouchers via voucher entries
        NpRvVoucherEntry.SetCurrentKey("Entry Type", "Document Type", "Document No.");
        NpRvVoucherEntry.SetFilter("Entry Type", '%1|%2',
            NpRvVoucherEntry."Entry Type"::"Issue Voucher",
            NpRvVoucherEntry."Entry Type"::"Top-up");
        if TempHeaderBuffer."Document Type" = TempHeaderBuffer."Document Type"::Invoice then
            NpRvVoucherEntry.SetRange("Document Type", NpRvVoucherEntry."Document Type"::Invoice);
        NpRvVoucherEntry.SetRange("Document No.", TempHeaderBuffer."Posted Document No.");
        NpRvVoucherEntry.SetRange("Document Line No.", TempLineBuffer."Line No.");
        AddVouchersOfEntries(NpRvVoucherEntry, Context);
    end;

    /// <summary>
    /// Adds the vouchers a posted invoice or credit memo issued from its payment: the change of a voucher worth more than the order, or the refund of a voucher payment. They are on no document line. A voucher the customer returned has a correction entry and is left out.
    /// </summary>
    internal procedure ProcessVouchersIssuedByPayment(var TempHeaderBuffer: Record "NPR Digital Doc. Header Buffer" temporary; var Context: Codeunit "NPR DigNotif Manifest Context")
    var
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
        DigitalNotifSetup: Record "NPR Digital Notification Setup";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        ExternalOrderNo: Code[20];
    begin
        DigitalNotifSetup := Context.Setup();
        if DigitalNotifSetup."Exclude Vouchers From Manifest" then
            exit;

        case TempHeaderBuffer."Document Type" of
            TempHeaderBuffer."Document Type"::Invoice:
                begin
                    SalesInvoiceHeader.SetLoadFields("NPR External Order No.");
                    if not SalesInvoiceHeader.Get(TempHeaderBuffer."Posted Document No.") then
                        exit;
                    ExternalOrderNo := SalesInvoiceHeader."NPR External Order No.";
                    NpRvVoucherEntry.SetRange("Document Type", NpRvVoucherEntry."Document Type"::Invoice);
                end;
            TempHeaderBuffer."Document Type"::"Credit Memo":
                begin
                    SalesCrMemoHeader.SetLoadFields("NPR External Order No.");
                    if not SalesCrMemoHeader.Get(TempHeaderBuffer."Posted Document No.") then
                        exit;
                    ExternalOrderNo := SalesCrMemoHeader."NPR External Order No.";
                    NpRvVoucherEntry.SetRange("Document Type", NpRvVoucherEntry."Document Type"::"Credit Memo");
                end;
            else
                exit;
        end;
        // Entries written before the posted number was fixed can carry another document's number. Only the order number keeps those of other orders out.
        if ExternalOrderNo = '' then
            exit;

        NpRvVoucherEntry.SetRange("Entry Type", NpRvVoucherEntry."Entry Type"::"Issue Voucher");
        NpRvVoucherEntry.SetRange("Document No.", TempHeaderBuffer."Posted Document No.");
        NpRvVoucherEntry.SetRange("Document Line No.", 0);
        NpRvVoucherEntry.SetRange(Correction, false);
        NpRvVoucherEntry.SetRange("External Document No.", ExternalOrderNo);
        AddVouchersOfEntries(NpRvVoucherEntry, Context);
    end;

    local procedure AddVouchersOfEntries(var NpRvVoucherEntry: Record "NPR NpRv Voucher Entry"; var Context: Codeunit "NPR DigNotif Manifest Context")
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
    begin
        if not NpRvVoucherEntry.FindSet() then
            exit;

        repeat
            NpRvVoucher.SetLoadFields("Voucher Type", SystemId, "Reference No.");
            if NpRvVoucher.Get(NpRvVoucherEntry."Voucher No.") then
                AddVoucherToManifest(NpRvVoucher, NpRvVoucher."Reference No.", Context);
        until NpRvVoucherEntry.Next() = 0;
    end;

    local procedure AddVoucherToManifest(NpRvVoucher: Record "NPR NpRv Voucher"; ReferenceNo: Text[50]; var Context: Codeunit "NPR DigNotif Manifest Context")
    var
        NpRvVoucherType: Record "NPR NpRv Voucher Type";
        NPDesignerManifestFacade: Codeunit "NPR NPDesignerManifestFacade";
    begin
        NpRvVoucherType.SetLoadFields(PDFDesignerTemplateId);
        if not NpRvVoucherType.Get(NpRvVoucher."Voucher Type") then
            exit;
        if NpRvVoucherType.PDFDesignerTemplateId = '' then
            exit;

        NPDesignerManifestFacade.AddAssetToManifest(
            Context.ManifestId(),
            Database::"NPR NpRv Voucher",
            NpRvVoucher.SystemId,
            ReferenceNo,
            NpRvVoucherType.PDFDesignerTemplateId);
        Context.RegisterAsset();
    end;
}
#endif
