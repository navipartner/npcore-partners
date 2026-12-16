#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
page 6248188 "NPR Ecom Sales Document"
{
    PageType = Document;
    UsageCategory = None;
    SourceTable = "NPR Ecom Sales Header";
    Caption = 'Ecommerce Sales Document';
    InsertAllowed = false;
    ModifyAllowed = false;
    DeleteAllowed = false;
    RefreshOnActivate = true;
    DataCaptionExpression = Format(Rec."Document Type") + ' ' + Rec."External No.";
    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'General';
                field("No."; Rec."External No.")
                {
                    ApplicationArea = NPRRetail;
                    Importance = Promoted;
                    ToolTip = 'Specifies the value of the No. field.';
                }
                field("Currency Code"; Rec."Currency Code")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Currency Code field.';
                }
                field("Ecommerce Store Code"; Rec."Ecommerce Store Code")
                {
                    ApplicationArea = NPRShopifyEcommerce;
                    ToolTip = 'Specifies the value of the Ecommerce Store Code field.';
                }
                group(OrderVisibilityGroup)
                {
                    ShowCaption = false;
                    Visible = Rec."Document Type" = Rec."Document Type"::Order;
                    field("Currency Exchange Rate"; Rec."Currency Exchange Rate")
                    {
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Currency Exchange Rate field.';
                    }
                    field("External Document No."; Rec."External Document No.")
                    {
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the External Document No. field.';
                    }
                    field("Your Reference"; Rec."Your Reference")
                    {
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Your Reference field.';
                    }
                }
                field("Location Code."; Rec."Location Code")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Location Code field.';
                }
                field("Price Excl. VAT"; Rec."Price Excl. VAT")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Price Excl. VAT field.';
                }
                field("Global Dimension 1 Code"; Rec."Global Dimension 1 Code")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Global Dimension 1 Code field.';
                }
                field("Global Dimension 2 Code"; Rec."Global Dimension 2 Code")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Global Dimension 2 Code field.';
                }
                field("Digital Notif. Entry Created"; Rec."Digital Notif. Entry Created")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies whether a digital notification entry has been created for this document.';
                }

                group(CultureAndLanguage)
                {
                    ShowCaption = false;
                    Visible = Rec."Language Tag" <> '';
                    field("Language Code"; Rec."Language Code")
                    {
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Language Code field.';
                    }
                    field("Language Tag"; Rec."Language Tag")
                    {
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the IETF language tag (RFC 5646) field.';
                    }
                }
            }
            group(sellToCustomer)
            {
                Caption = 'Sell-to Customer';
                field("Sell-to Customer No."; Rec."Sell-to Customer No.")
                {
                    Caption = 'Customer No.';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Customer No. field.';
                }
                field("Sell-to Name"; Rec."Sell-to Name")
                {
                    Caption = 'Name';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Name field.';
                }
                field("Sell-to Address"; Rec."Sell-to Address")
                {
                    Caption = 'Address';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Address field.';
                }
                field("Sell-to Address 2"; Rec."Sell-to Address 2")
                {
                    Caption = 'Address 2';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Address 2 field.';
                }
                field("Sell-to Post Code"; Rec."Sell-to Post Code")
                {
                    Caption = 'Post Code';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Post Code field.';
                }
                field("Sell-to Country Code"; Rec."Sell-to Country Code")
                {
                    Caption = 'Country Code';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Country Code field.';
                }
                field("Sell-to County"; Rec."Sell-to County")
                {
                    Caption = 'County';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the County field.';
                }
                field("Sell-to City"; Rec."Sell-to City")
                {
                    Caption = 'City';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the City field.';
                }
                field("Sell-to Contact"; Rec."Sell-to Contact")
                {
                    Caption = 'Contact';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Contact field.';
                }
                field("Sell-to Email"; Rec."Sell-to Email")
                {
                    Caption = 'Email';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Email field.';
                }
                group(SellToInvoiceEmailVisibilityGroup)
                {
                    ShowCaption = false;
                    Visible = Rec."Document Type" = Rec."Document Type"::Order;
                    field("Sell-to Invoice Email"; Rec."Sell-to Invoice Email")
                    {
                        Caption = 'Invoice Email';
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Invoice Email field.';
                    }
                }
                field("Sell-to Phone No."; Rec."Sell-to Phone No.")
                {
                    Caption = 'Phone No.';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Phone No. field.';
                }
                field("Sell-to VAT Registration No."; Rec."Sell-to VAT Registration No.")
                {
                    Caption = 'VAT Registration No.';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the VAT Registration No. field.';
                }
                group(CustomerTypeVisibilityGroup)
                {
                    ShowCaption = false;
                    Visible = ShowCustomerTypeField;
                    field("Sell-to Customer Type"; Rec."Sell-to Customer Type")
                    {
                        Caption = 'Type';
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Type field.';
                    }
                }
                group(CustomerTemplatesVisibilityGroup)
                {
                    ShowCaption = false;
                    Visible = ShowCustomerTemplateFields;
                    field("Customer Template"; Rec."Customer Template")
                    {
                        Caption = 'Customer Template';
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Customer Template field.';
                    }

                    field("Configuration Template"; Rec."Configuration Template")
                    {
                        Caption = 'Configuration Template';
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Configuration Template field.';
                    }
                }
                field("Sell-to EAN"; Rec."Sell-to EAN")
                {
                    Caption = 'EAN';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the EAN field.';
                }

            }
            group(ShipToCustomer)
            {
                Caption = 'Ship-to Customer';
                field("Ship-to Name"; Rec."Ship-to Name")
                {
                    Caption = 'Name';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Name field.';
                }
                field("Ship-to Address"; Rec."Ship-to Address")
                {
                    Caption = 'Address';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Address field.';
                }
                field("Ship-to Address 2"; Rec."Ship-to Address 2")
                {
                    Caption = 'Address 2';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Address 2 field.';
                }
                field("Ship-to Post Code"; Rec."Ship-to Post Code")
                {
                    Caption = 'Post Code';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Ship-to Post Code field.';
                }
                field("Ship-to Country Code"; Rec."Ship-to Country Code")
                {
                    Caption = 'Country Code';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Ship-to Country Code field.';
                }
                field("Ship-to County"; Rec."Ship-to County")
                {
                    Caption = 'County';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Ship-to County field.';
                }
                field("Ship-to City"; Rec."Ship-to City")
                {
                    Caption = 'City';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Ship-to City field.';
                }
                field("Ship-to Contact"; Rec."Ship-to Contact")
                {
                    Caption = 'Contact';
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Ship-to Contact field.';
                }
            }
            Group(Shipment)
            {
                Caption = 'Shipment';
                group(ShipmentMethod)
                {
                    Caption = 'Shipment Method';
                    field("Shipment Method Code"; Rec."Shipment Method Code")
                    {
                        Caption = 'Shipment Method Code';
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Shipment Method Code field.';
                    }
                    field("Shipment Service"; Rec."Shipment Service")
                    {
                        Caption = 'Shipment Service';
                        ApplicationArea = NPRRetail;
                        ToolTip = 'Specifies the value of the Shipment Service field.';
                    }
                }
            }
            part(SalesLines; "NPR Ecom Sales Doc Sub")
            {
                ApplicationArea = NPRRetail;
                SubPageLink = "External Document No." = field("External No."), "Document Type" = field("Document Type");
                UpdatePropagation = Both;
            }
            part(PaymentLines; "NPR Ecom Sales Doc Pmt Sub")
            {
                ApplicationArea = NPRRetail;
                SubPageLink = "External Document No." = field("External No."), "Document Type" = field("Document Type");
                UpdatePropagation = Both;
            }
            part(VouchersSubPage; "NPR Ecom Voucher Sub")
            {
                Caption = 'Vouchers';
                ApplicationArea = NPRRetail;
                UpdatePropagation = Both;
            }
            part(MembershipsSubPage; "NPR Ecom Membership Sub")
            {
                Caption = 'Memberships';
                ApplicationArea = NPRRetail;
                UpdatePropagation = Both;
            }
            part(TicketsSubPage; "NPR Ecom Ticket Sub")
            {
                Caption = 'Tickets';
                ApplicationArea = NPRRetail;
                UpdatePropagation = Both;
            }
            part(CouponsSubPage; "NPR Ecom Coupon Sub")
            {
                Caption = 'Coupons';
                ApplicationArea = NPRRetail;
                UpdatePropagation = Both;
            }
            part(WalletsSubPage; "NPR Ecom Wallet Sub")
            {
                Caption = 'Wallets';
                ApplicationArea = NPRRetail;
                UpdatePropagation = Both;
            }
        }
        area(factboxes)
        {
            part(IncEcomDocFactBox; "NPR Ecom Doc FactBox")
            {
                Caption = 'Processing Information';
                ApplicationArea = NPRRetail;
                SubPageLink = "External No." = field("External No."), "Document Type" = field("Document Type");
                UpdatePropagation = Both;
            }
            systempart(Control1905767507; Notes)
            {
                ApplicationArea = NPRRetail;
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(CaptureVirtualItems)
            {
                Caption = 'Capture Virtual Items';
                ToolTip = 'Capture Virtual Items';
                ApplicationArea = NPRRetail;
                Image = Payment;
                trigger OnAction()
                var
                    EcomSaleDocCaptureProcess: Codeunit "NPR EcomSaleDocCaptureProcess";
                    ConfirmManagement: Codeunit "Confirm Management";
                    ConfirmVirtualItemCaptureLbl: Label 'Are you sure you want to capture the virtual item?';
                begin
                    if not ConfirmManagement.GetResponseOrDefault(ConfirmVirtualItemCaptureLbl, true) then
                        exit;
                    EcomSaleDocCaptureProcess.SetUpdateRetryCount(false);
                    EcomSaleDocCaptureProcess.SetShowError(true);
                    EcomSaleDocCaptureProcess.Run(Rec);
                end;
            }
            action(Process)
            {
                Caption = 'Process';
                ToolTip = 'Process the selected entry';
                ApplicationArea = NPRRetail;
                Image = NextRecord;
                trigger OnAction()
                var
                    EcomSalesDocConfirm: Codeunit "NPR Ecom Sales Doc Confirm";
                begin
                    EcomSalesDocConfirm.SetShowError(true);
                    EcomSalesDocConfirm.SetUpdateRetryCount(false);
                    EcomSalesDocConfirm.Run(Rec);
                end;
            }
            action(SendDigitalNotification)
            {
                Caption = 'Send Digital Assets Notification';
                ToolTip = 'Send a Digital Assets notification email (manifest URL with tickets, vouchers, coupons, wallets, member cards) to the customer.';
                ApplicationArea = NPRRetail;
                Image = Email;

                trigger OnAction()
                var
                    DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
                begin
                    DigitalOrderNotifMgt.SendDigitalOrderNotificationManual(Rec, "NPR Dig. Notif. Type"::"Digital Assets");
                    CurrPage.Update(false);
                end;
            }
            action(SendOrderConfirmationNotification)
            {
                Caption = 'Send Order Confirmation Notification';
                ToolTip = 'Send an order confirmation email (full order content, no manifest URL) to the customer.';
                ApplicationArea = NPRRetail;
                Image = Email;

                trigger OnAction()
                var
                    DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
                begin
                    DigitalOrderNotifMgt.SendDigitalOrderNotificationManual(Rec, "NPR Dig. Notif. Type"::"Order Confirmation");
                    CurrPage.Update(false);
                end;
            }
        }
        area(Navigation)
        {
            action(Dimensions)
            {
                Caption = 'Dimensions';
                Image = Dimensions;
                ApplicationArea = NPRRetail;
                ToolTip = 'View the dimension set assigned to this document.';
                trigger OnAction()
                var
                    DimMgt: Codeunit DimensionManagement;
                    DimSetIdLbl: Label '%1 %2', Locked = true;
                begin
                    DimMgt.ShowDimensionSet(Rec."Dimension Set ID", StrSubstNo(DimSetIdLbl, CurrPage.Caption(), Rec."External No."));
                end;
            }
            action(RelatedSalesDocuments)
            {
                Caption = 'Related Sales Documents';
                ToolTip = 'Open related sales documents';
                ApplicationArea = NPRRetail;
                Image = RelatedInformation;
                trigger OnAction()
                var
                    EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
                begin
                    EcomSalesDocUtils.OpenRelatedSalesDocumentsFromEcomDoc(Rec);
                end;
            }
            action(DigitalNotificationEntries)
            {
                Caption = 'Digital Notification Entries';
                ToolTip = 'Open digital notification entries related to this document.';
                ApplicationArea = NPRRetail;
                Image = SendTo;
                RunObject = Page "NPR Digital Notif. Entries";
                RunPageLink = "Source Document Id" = field(SystemId);
            }
            action("Retail Vouchers")
            {
                Caption = 'Vouchers';
                Image = Certificate;
                ToolTip = 'View all vouchers linked to this document, including archived ones.';
                ApplicationArea = NPRRetail;

                trigger OnAction()
                var
                    EcomCreateVchrProcess: Codeunit "NPR EcomCreateVchrProcess";
                begin
                    EcomCreateVchrProcess.ShowRelatedVouchersAction(Rec);
                end;
            }
            action("Retail Coupons")
            {
                Caption = 'Coupons';
                Image = Voucher;
                ToolTip = 'View issued coupons linked to this document.';
                ApplicationArea = NPRRetail;

                trigger OnAction()
                var
                    EcomCreateCouponProcess: Codeunit "NPR EcomCreateCouponProcess";
                begin
                    EcomCreateCouponProcess.ShowRelatedCouponsAction(Rec);
                end;
            }
            action("Retail Tickets")
            {
                Caption = 'Tickets';
                Image = Agreement;
                ToolTip = 'View linked tickets';
                ApplicationArea = NPRRetail;

                trigger OnAction()
                var
                    EcomCreateTicketProcess: Codeunit "NPR EcomCreateTicketProcess";
                begin
                    EcomCreateTicketProcess.ShowRelatedTicketsAction(Rec);
                end;
            }
            action("Attraction Wallets")
            {
                Caption = 'Attraction Wallets';
                Image = CreateBinContent;
                ToolTip = 'View created attraction wallets linked to this document.';
                ApplicationArea = NPRRetail;

                trigger OnAction()
                var
                    EcomCreateWalletMgt: Codeunit "NPR EcomCreateWalletMgt";
                begin
                    EcomCreateWalletMgt.ShowRelatedWalletsAction(Rec);
                end;
            }
            action(ChangeTicketToken)
            {
                Caption = 'Change Ticket Reservation Token';
                Image = Change;
                ToolTip = 'Assign a registered reservation token to this document if ticket wasn''t processed successfully.';
                ApplicationArea = NPRRetail;
                Enabled = ChangeTicketTokenEnabled;
                trigger OnAction()
                var
                    EcomCreateTicketImpl: Codeunit "NPR EcomCreateTicketImpl";
                begin
                    EcomCreateTicketImpl.ChangeEcommerceTicketReservationToken(Rec);
                    CurrPage.Update(false);
                end;
            }

            action(Memberships)
            {
                Caption = 'Memberships';
                Image = ContactPerson;
                ToolTip = 'View linked memberships';
                ApplicationArea = NPRRetail;

                trigger OnAction()
                var
                    EcomCreateMMShipProcess: Codeunit "NPR EcomCreateMMShipProcess";
                begin
                    EcomCreateMMShipProcess.ShowRelatedMembershipsAction(Rec);
                end;
            }
        }

        area(Promoted)
        {
            group(Home)
            {
                actionref(Process_Promoted; Process) { }
                actionref(CaptureVirtualItems_Promoted; CaptureVirtualItems) { }
                actionref(Sales_Documents; RelatedSalesDocuments) { }
            }
            group(Navigate)
            {
                actionref(Dimensions_Promoted; Dimensions) { }
                actionref(ChangeTicketToken_Promoted; ChangeTicketToken) { }
            }
        }
    }
    var
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        ChangeTicketTokenEnabled: Boolean;
        ShowCustomerTypeField: Boolean;
        ShowCustomerTemplateFields: Boolean;
        _SubpagesBackgroundTaskId: Integer;
        _SubpagesPendingForSystemId: Guid;
        _SubpagesLoadedForSystemId: Guid;

    trigger OnOpenPage()
    begin
        HandleCustomerTypeAndTemplatesVisiblityFields();
    end;

    trigger OnAfterGetRecord()
    begin
        HandleCustomerTypeAndTemplatesVisiblityFields();
        ChangeTicketTokenEnabled := (Rec."Ticket Processing Status" <> Rec."Ticket Processing Status"::Processed) and (Rec."Document Type" = Rec."Document Type"::Order) and
               Rec."Tickets Exist";
    end;

    trigger OnAfterGetCurrRecord()
    begin
        EnqueueSubpagesRefresh(Rec);
    end;

    trigger OnPageBackgroundTaskCompleted(TaskId: Integer; Results: Dictionary of [Text, Text])
    var
        AllSubpagesLoaded: Boolean;
    begin
        if TaskId <> _SubpagesBackgroundTaskId then
            exit; // stale completion from a previous header
        // Route the task results to each virtual-item subpage. Each PopulateXSubpage returns whether
        // its payload was present; we require ALL subpages to have loaded before promoting Pending ->
        // Loaded. If any is missing, leave Loaded clear so the next OnAfterGetCurrRecord on the same
        // doc retries. Future subpages add one helper + one line here.
        AllSubpagesLoaded := PopulateVouchersSubpage(Results);
        AllSubpagesLoaded := PopulateMembershipsSubpage(Results) and AllSubpagesLoaded;
        AllSubpagesLoaded := PopulateTicketsSubpage(Results) and AllSubpagesLoaded;
        AllSubpagesLoaded := PopulateCouponsSubpage(Results) and AllSubpagesLoaded;
        AllSubpagesLoaded := PopulateWalletsSubpage(Results) and AllSubpagesLoaded;
        if AllSubpagesLoaded then
            _SubpagesLoadedForSystemId := _SubpagesPendingForSystemId
        else
            Clear(_SubpagesLoadedForSystemId);
        Clear(_SubpagesPendingForSystemId);
    end;

    trigger OnPageBackgroundTaskError(TaskId: Integer; ErrorCode: Text; ErrorText: Text; ErrorCallStack: Text; var IsHandled: Boolean)
    begin
        if TaskId <> _SubpagesBackgroundTaskId then begin
            IsHandled := true;
            exit;
        end;
        // Clear pending without promoting to loaded — next OnAfterGetCurrRecord will retry.
        Clear(_SubpagesPendingForSystemId);
        Clear(_SubpagesLoadedForSystemId);
        ClearAllSubpages();
        IsHandled := true;
    end;

    local procedure PopulateVouchersSubpage(Results: Dictionary of [Text, Text]) PayloadPresent: Boolean
    var
        EcomDocSubpagesTask: Codeunit "NPR Ecom Doc Subpages Task";
        PayloadText: Text;
    begin
        PayloadPresent := Results.Get(EcomDocSubpagesTask.VouchersResultKeyTok(), PayloadText);
        if PayloadPresent then
            CurrPage.VouchersSubPage.Page.PopulateFromJsonText(PayloadText)
        else
            CurrPage.VouchersSubPage.Page.ClearContents();
    end;

    local procedure PopulateMembershipsSubpage(Results: Dictionary of [Text, Text]) PayloadPresent: Boolean
    var
        EcomDocSubpagesTask: Codeunit "NPR Ecom Doc Subpages Task";
        PayloadText: Text;
    begin
        PayloadPresent := Results.Get(EcomDocSubpagesTask.MembershipsResultKeyTok(), PayloadText);
        if PayloadPresent then
            CurrPage.MembershipsSubPage.Page.PopulateFromJsonText(PayloadText)
        else
            CurrPage.MembershipsSubPage.Page.ClearContents();
    end;

    local procedure PopulateTicketsSubpage(Results: Dictionary of [Text, Text]) PayloadPresent: Boolean
    var
        EcomDocSubpagesTask: Codeunit "NPR Ecom Doc Subpages Task";
        PayloadText: Text;
    begin
        PayloadPresent := Results.Get(EcomDocSubpagesTask.TicketsResultKeyTok(), PayloadText);
        if PayloadPresent then
            CurrPage.TicketsSubPage.Page.PopulateFromJsonText(PayloadText)
        else
            CurrPage.TicketsSubPage.Page.ClearContents();
    end;

    local procedure PopulateCouponsSubpage(Results: Dictionary of [Text, Text]) PayloadPresent: Boolean
    var
        EcomDocSubpagesTask: Codeunit "NPR Ecom Doc Subpages Task";
        PayloadText: Text;
    begin
        PayloadPresent := Results.Get(EcomDocSubpagesTask.CouponsResultKeyTok(), PayloadText);
        if PayloadPresent then
            CurrPage.CouponsSubPage.Page.PopulateFromJsonText(PayloadText)
        else
            CurrPage.CouponsSubPage.Page.ClearContents();
    end;

    local procedure PopulateWalletsSubpage(Results: Dictionary of [Text, Text]) PayloadPresent: Boolean
    var
        EcomDocSubpagesTask: Codeunit "NPR Ecom Doc Subpages Task";
        PayloadText: Text;
    begin
        PayloadPresent := Results.Get(EcomDocSubpagesTask.WalletsResultKeyTok(), PayloadText);
        if PayloadPresent then
            CurrPage.WalletsSubPage.Page.PopulateFromJsonText(PayloadText)
        else
            CurrPage.WalletsSubPage.Page.ClearContents();
    end;

    local procedure ClearAllSubpages()
    begin
        CurrPage.VouchersSubPage.Page.ClearContents();
        CurrPage.MembershipsSubPage.Page.ClearContents();
        CurrPage.TicketsSubPage.Page.ClearContents();
        CurrPage.CouponsSubPage.Page.ClearContents();
        CurrPage.WalletsSubPage.Page.ClearContents();
    end;

    local procedure EnqueueSubpagesRefresh(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomDocSubpagesTask: Codeunit "NPR Ecom Doc Subpages Task";
        Sync: Codeunit "NPR Ecom Subpages Sync";
        Params: Dictionary of [Text, Text];
        WasDirty: Boolean;
    begin
        // Single background task feeds all virtual-item subpages for this document.
        // extend the task's OnRun and the completion routing
        // above without changing this entry point or any subpage's PBT plumbing.
        // If a subpage action (e.g. Process Virtual Item on EcomSalesDocSub) just mutated this
        // doc's data, Sync.ConsumeDirty drops the page-local Loaded cache so the check below
        // falls through to a fresh PBT. When dirty AND a PBT is already in flight, we must cancel
        // and re-enqueue — the in-flight task has pre-mutation data and would otherwise complete
        // and promote stale state to Loaded.
        WasDirty := Sync.ConsumeDirty(EcomSalesHeader.SystemId);
        if WasDirty then
            Clear(_SubpagesLoadedForSystemId);
        if EcomSalesHeader.SystemId = _SubpagesLoadedForSystemId then
            exit; // already loaded for this doc — skip redundant refresh on focus/CurrPage.Update
        if (not WasDirty) and (EcomSalesHeader.SystemId = _SubpagesPendingForSystemId) then
            exit; // load already in flight and no mutation since — let it complete
        if _SubpagesBackgroundTaskId <> 0 then
            CurrPage.CancelBackgroundTask(_SubpagesBackgroundTaskId);
        _SubpagesPendingForSystemId := EcomSalesHeader.SystemId;
        Clear(_SubpagesLoadedForSystemId);
        ClearAllSubpages();
        Params.Add(EcomDocSubpagesTask.HeaderSystemIdParamTok(), Format(EcomSalesHeader.SystemId, 0, 4));
        CurrPage.EnqueueBackgroundTask(_SubpagesBackgroundTaskId, Codeunit::"NPR Ecom Doc Subpages Task", Params);
    end;

    local procedure HandleCustomerTypeAndTemplatesVisiblityFields(): Boolean
    begin
        if Rec."API Version Date" = EcomSalesDocImplV2.GetApiVersion() then begin
            ShowCustomerTypeField := false;
            ShowCustomerTemplateFields := true;
        end else begin
            ShowCustomerTypeField := true;
            ShowCustomerTemplateFields := false;
        end;
    end;
}
#endIf
