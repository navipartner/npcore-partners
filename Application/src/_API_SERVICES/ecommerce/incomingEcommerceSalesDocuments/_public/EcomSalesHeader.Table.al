table 6151258 "NPR Ecom Sales Header"
{
    DataClassification = CustomerContent;
    Caption = 'Ecommerce Sales Header';
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    DrillDownPageId = "NPR Ecom Sales Documents";
    LookupPageId = "NPR Ecom Sales Documents";
#endif
    fields
    {
        field(1; "Entry No."; Biginteger)
        {
            DataClassification = CustomerContent;
            Caption = 'Entry No.';
            Autoincrement = true;
        }
        field(2; "External No."; Code[20])
        {
            DataClassification = CustomerContent;
            Caption = 'External No.';
        }
        field(30; "Document Type"; Enum "NPR Ecom Sales Doc Type")
        {
            DataClassification = CustomerContent;
            Caption = 'Document Type';
        }
        field(60; "Creation Status"; Enum "NPR EcomSalesDocCrtStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Creation Status';
        }
        field(70; "Currency Code"; Code[10])
        {
            DataClassification = CustomerContent;
            Caption = 'Currency Code';
            TableRelation = Currency.Code;
        }
        field(80; "Currency Exchange Rate"; Decimal)
        {
            DataClassification = CustomerContent;
            Caption = 'Currency Exchange Rate';
        }
        field(90; "External Document No."; Code[35])
        {
            DataClassification = CustomerContent;
            Caption = 'External Document No.';
        }
        field(110; "Your Reference"; Text[35])
        {
            DataClassification = CustomerContent;
            Caption = 'Your Reference';
        }
        field(140; "Price Excl. VAT"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Price Excl. VAT';
        }
        field(160; Amount; Decimal)
        {
            AutoFormatExpression = Rec."Currency Code";
            AutoFormatType = 1;
            Caption = 'Amount';
            FieldClass = FlowField;
            Editable = false;
            CalcFormula = sum("NPR Ecom Sales Line"."Line Amount" where("Document Entry No." = field("Entry No.")));
        }
        field(170; "Invoiced Amount"; Decimal)
        {
            Editable = false;
            AutoFormatExpression = Rec."Currency Code";
            AutoFormatType = 1;
            Caption = 'Invoiced Amount';
            FieldClass = FlowField;
            CalcFormula = sum("NPR Ecom Sales Line"."Invoiced Amount" where("Document Entry No." = field("Entry No.")));
        }
        field(180; "Received Date"; Date)
        {
            DataClassification = CustomerContent;
            Caption = 'Received Date';
        }
        field(190; "Received Time"; Time)
        {
            DataClassification = CustomerContent;
            Caption = 'Received Time';
        }
        field(200; "Created Doc No."; Code[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Created Document No.';
        }
        field(210; "Location Code"; Code[10])
        {
            DataClassification = CustomerContent;
            Caption = 'Location Code';
        }
        field(1000; "Created Date"; Date)
        {
            DataClassification = CustomerContent;
            Caption = 'Created Date';
        }
        field(1001; "Created Time"; Time)
        {
            DataClassification = CustomerContent;
            Caption = 'Created Time';
        }
        field(1010; "Created By User Name"; Code[50])
        {
            DataClassification = CustomerContent;
            Caption = 'Created By User Name';
            TableRelation = User."User Name";
        }
        field(1020; "Created By User Id"; Guid)
        {
            DataClassification = CustomerContent;
            Caption = 'Created By User Id';
            TableRelation = User;
        }
        field(1130; "Last Error Message"; Text[500])
        {
            DataClassification = CustomerContent;
            Caption = 'Last Error Message';
        }
        field(1140; "Last Error Date"; Date)
        {
            DataClassification = CustomerContent;
            Caption = 'Last Error Date';
        }
        field(1141; "Last Error Time"; Time)
        {
            DataClassification = CustomerContent;
            Caption = 'Last Error Time';
        }
        field(1150; "Last Error Rcvd By User Name"; Code[50])
        {
            DataClassification = CustomerContent;
            Caption = 'Last Error Received By User Name';
            TableRelation = User."User Name";
        }
        field(1160; "Last Error Rcvd By User Id"; Code[50])
        {
            DataClassification = CustomerContent;
            Caption = 'Last Error Received By User id';
            TableRelation = User;
        }
        field(1200; "Captured Payment Amount"; Decimal)
        {
            Editable = false;
            FieldClass = FlowField;
            AutoFormatExpression = Rec."Currency Code";
            AutoFormatType = 1;
            Caption = 'Captured Payment Amount';
            CalcFormula = Sum("NPR Ecom Sales Pmt. Line"."Captured Amount" where("Document Entry No." = field("Entry No.")));
        }
        field(1210; "Payment Amount"; Decimal)
        {
            CalcFormula = Sum("NPR Ecom Sales Pmt. Line".Amount where("Document Entry No." = field("Entry No.")));
            Caption = 'Payment Amount';
            Editable = false;
            FieldClass = FlowField;
            AutoFormatExpression = Rec."Currency Code";
            AutoFormatType = 1;
        }
        field(1211; "Invoiced Payment Amount"; Decimal)
        {
            CalcFormula = Sum("NPR Ecom Sales Pmt. Line"."Invoiced Amount" where("Document Entry No." = field("Entry No.")));
            Caption = 'Invoiced Payment Amount';
            Editable = false;
            FieldClass = FlowField;
            AutoFormatExpression = Rec."Currency Code";
            AutoFormatType = 1;
        }
        field(1220; "Posting Status"; Enum "NPR EcomSalesDocPostStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Posting Status';
        }
        field(1230; "Process Retry Count"; Integer)
        {
            DataClassification = CustomerContent;
            Caption = 'Process Retry Count';
            BlankZero = true;
        }
        field(2000; "Sell-to Customer No."; Code[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Customer No.';
        }
        field(2010; "Sell-to Customer Type"; Text[250])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Customer Type';
            TableRelation = "NPR Magento Tax Class";
        }
        field(2020; "Sell-to Name"; Text[150])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Name';
        }
        field(2040; "Sell-to Address"; Text[100])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Address';
        }
        field(2050; "Sell-to Address 2"; Text[50])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Address 2';
        }
        field(2060; "Sell-to Post Code"; Code[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Post Code';
            TableRelation = "Post Code";
        }
        field(2061; "Sell-to Country Code"; Code[10])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Country Code';
            TableRelation = "Country/Region";
        }
        field(2070; "Sell-to County"; Text[30])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to County';
        }
        field(2080; "Sell-to City"; Text[30])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to City';
        }
        field(2090; "Sell-to Email"; Text[80])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Email';
        }
        field(2100; "Sell-to Phone No."; Text[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Phone No.';
        }
        field(2110; "Sell-to Invoice Email"; Text[80])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Invoice Email';
        }
        field(2120; "Sell-to VAT Registration No."; Text[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to VAT Registration No';
        }
        field(2130; "Sell-to Contact"; Text[100])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to Contact';
        }
        field(2140; "Sell-to EAN"; Code[13])
        {
            DataClassification = CustomerContent;
            Caption = 'Sell-to EAN';
        }
        field(3000; "Ship-to Name"; Text[150])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Name';
        }
        field(3020; "Ship-to Address"; Text[100])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Address';
        }
        field(3030; "Ship-to Address 2"; Text[50])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Customer Address 2';
        }
        field(3040; "Ship-to Post Code"; Text[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Post Code';
            TableRelation = "Post Code";
        }
        field(3050; "Ship-to Country Code"; Code[10])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Country Code';
            TableRelation = "Country/Region";
        }
        field(3060; "Ship-to County"; Text[30])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to County';
        }
        field(3070; "Ship-to City"; Text[30])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to City';
        }
        field(3080; "Ship-to Contact"; Text[100])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Contact';
        }
        field(3090; "Ship-to Phone No."; Text[30])
        {
            DataClassification = CustomerContent;
            Caption = 'Ship-to Phone No.';
        }
        field(4000; "Shipment Method Code"; Text[50])
        {
            DataClassification = CustomerContent;
            Caption = 'Shipment Method Code';
            TableRelation = "NPR Magento Shipment Mapping";
        }
        field(4010; "Shipment Service"; Code[50])
        {
            Caption = 'Shipment Service';
            DataClassification = CustomerContent;
        }
        field(4020; "Customer Template"; Code[20])
        {
            DataClassification = CustomerContent;
            Caption = 'Customer Template';
        }
        field(4030; "Configuration Template"; Code[10])
        {
            DataClassification = CustomerContent;
            Caption = 'Configuration Template';
        }
        field(4040; "API Version Date"; Date)
        {
            DataClassification = CustomerContent;
            Caption = 'API Version Date';
        }
        field(4050; "Requested API Version Date"; Date)
        {
            DataClassification = CustomerContent;
            Caption = 'Requested API Version Date';
        }
        field(5000; "Bucket Id"; Integer)
        {
            Caption = 'Bucket Id';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(5049; "Virtual Items Exist"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Virtual Items Exist';
        }
        field(5050; "Vouchers Exist"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Vouchers Exist';
        }
        field(5051; "Tickets Exist"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Tickets Exist';
        }
        field(5052; "Ticket Reservation Token"; Text[100])
        {
            DataClassification = CustomerContent;
            Caption = 'Ticket Reservation Token';
        }
        field(5053; "Memberships Exist"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Memberships Exist';
        }
        field(5054; "Coupons Exist"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Coupons Exist';
        }
        field(5055; "Attraction Wallets Exist"; Boolean)
        {
            DataClassification = CustomerContent;
            Caption = 'Attraction Wallets Exist';
        }
        field(5080; "Voucher Processing Status"; Enum "NPR EcomVoucherStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Voucher Processing Status';
        }
        field(5081; "Ticket Processing Status"; Enum "NPR EcomTicketStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Ticket Processing Status';
        }
        field(5082; "Ticket Retry Count"; Integer)
        {
            DataClassification = CustomerContent;
            Caption = 'Ticket Retry Count';
            BlankZero = true;
        }
        field(5083; "Membership Processing Status"; Enum "NPR EcomMembershipStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Membership Processing Status';
        }
        field(5084; "Coupon Processing Status"; Enum "NPR EcomCouponStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Coupon Processing Status';
        }
        field(5085; "Attr. Wallet Processing Status"; Enum "NPR EcomH_WalletProcessStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Attr. Wallet Processing Status';
        }
        field(5090; "Capture Processing Status"; Enum "NPR Ecom Capture Status")
        {
            DataClassification = CustomerContent;
            Caption = 'Capture Processing Status';
        }
        field(5100; "Capture Retry Count"; Integer)
        {
            DataClassification = CustomerContent;
            Caption = 'Capture Retry Count';
            BlankZero = true;
        }
        field(5150; "Last Capture Error Message"; Text[500])
        {
            DataClassification = CustomerContent;
            Caption = 'Last Capture Error Message';
        }
        field(3; "Last Posting Error Message"; Text[500])
        {
            DataClassification = CustomerContent;
            Caption = 'Last Posting Error Message';
        }
        field(4; "Posting Retry Count"; Integer)
        {
            DataClassification = CustomerContent;
            Caption = 'Posting Retry Count';
            BlankZero = true;
        }
        field(5; "Last Posting Retry At"; DateTime)
        {
            DataClassification = CustomerContent;
            Caption = 'Last Posting Retry At';
        }
        field(5160; "Virtual Items Process Status"; Enum "NPR EcomVirtualItemDocStatus")
        {
            DataClassification = CustomerContent;
            Caption = 'Virtual Items Processing Status';
        }
#if not BC17
        field(4090; "Ecommerce Store Code"; Code[20])
        {
            Caption = 'Ecommerce Store Code';
            DataClassification = CustomerContent;
        }

        field(5170; "Sell-to Invoice Phone No."; Text[30])
        {
            Caption = 'Sell-to Invoice Phone No.';
            DataClassification = CustomerContent;
        }
#endif
        field(5180; "Ticket Holder Name"; Text[100])
        {
            Caption = 'Ticket Holder Name';
            DataClassification = CustomerContent;
            ObsoleteState = Pending;
            ObsoleteTag = '2027-04-15';
            ObsoleteReason = 'Derived from Sell-to Name instead.';
        }
        field(5190; "Ticket Holder Preferred Lang"; Code[10])
        {
            Caption = 'Ticket Holder Preferred Language';
            DataClassification = CustomerContent;
            TableRelation = Language.Code;
            ObsoleteState = Pending;
            ObsoleteTag = '2027-04-15';
            ObsoleteReason = 'Not supported.';
        }
        field(5200; "External Document Id"; Text[100])
        {
            DataClassification = CustomerContent;
            Caption = 'External Document Id';
        }
        field(5210; "Global Dimension 1 Code"; Code[20])
        {
            CaptionClass = '1,1,1';
            Caption = 'Global Dimension 1 Code';
            DataClassification = CustomerContent;
            TableRelation = "Dimension Value".Code where("Global Dimension No." = const(1));
            Editable = false;
        }
        field(5220; "Global Dimension 2 Code"; Code[20])
        {
            CaptionClass = '1,1,2';
            Caption = 'Global Dimension 2 Code';
            DataClassification = CustomerContent;
            TableRelation = "Dimension Value".Code where("Global Dimension No." = const(2));
            Editable = false;
        }
        field(5230; "Dimension Set ID"; Integer)
        {
            Caption = 'Dimension Set ID';
            DataClassification = SystemMetadata;
        }
        field(5240; "Document Source"; Enum "NPR Ecom Sales Doc Source")
        {
            Caption = 'Document Source';
            DataClassification = SystemMetadata;
        }
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
        field(5250; "Digital Notif. Entry Created"; Boolean)
        {
            Caption = 'Digital Notif. Entry Created';
            Editable = false;
            FieldClass = FlowField;
            CalcFormula = exist("NPR Digital Notification Entry" where("Source Document Id" = field(SystemId)));
        }
#endif
        field(5260; "Language Tag"; Text[80])
        {
            Caption = 'Language Tag';
            DataClassification = CustomerContent;
        }
        field(5270; "Language Code"; Code[10])
        {
            Caption = 'Language Code';
            DataClassification = CustomerContent;
            TableRelation = Language.Code;
        }
    }
    keys
    {
        key(Key1; "Entry No.")
        {
            Clustered = true;
        }
        key(Key2; "Document Type", "External No.")
        {
        }
        key(CreationStatus; "Document Type", "Creation Status")
        {
        }
        key(DocTypeStatusRetry; "Document Type", "Creation Status", "Process Retry Count")
        {
        }
        key(CreatedDateSorting; SystemCreatedAt)
        {
        }
        key(SellToEmail; "Sell-to Email", SystemCreatedAt)
        {
        }
        key(SellToInvoiceEmail; "Sell-to Invoice Email", SystemCreatedAt)
        {
        }
        key(VoucherProcessing; "Document Type", "Creation Status", "Vouchers Exist", "Capture Processing Status", "Voucher Processing Status", "Bucket Id")
        {
        }
        key(TicketProcessing; "Document Type", "Creation Status", "Tickets Exist", "Capture Processing Status", "Ticket Processing Status", "Bucket Id")
        {
        }
        key(MembershipProcessing; "Document Type", "Creation Status", "Memberships Exist", "Capture Processing Status", "Membership Processing Status", "Bucket Id")
        {
        }
        key(CaptureProcessing; "Creation Status", "Virtual Items Exist", "Capture Processing Status", "Bucket Id", "Capture Retry Count")
        {
        }
        key(VirtualItemProcessing; "Document Type", "Creation Status", "Virtual Items Exist", "Virtual Items Process Status", "Bucket Id", "Process Retry Count")
        {
        }
        key(CouponProcessing; "Document Type", "Creation Status", "Coupons Exist", "Capture Processing Status", "Coupon Processing Status", "Bucket Id") { }
        key(WalletProcessing; "Document Type", "Creation Status", "Attraction Wallets Exist", "Capture Processing Status", "Attr. Wallet Processing Status", "Bucket Id") { }
        key(AutoPostWatch; "Document Type", "Creation Status", "Virtual Items Exist", "Posting Status") { }
        key(RowVersion; SystemRowVersion) { }
    }
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    trigger OnDelete()
    var
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
    begin
        SpfyPaymentGatewayHdlr.KeepBillingEventIds(Rec);
        EcomSalesDocUtils.DeleteSalesDocSalesLines(Rec);
        EcomSalesDocUtils.DeleteSalesDocPaymentLines(Rec);
        EcomSalesDocUtils.DeleteMagentoPaymentLines(Rec);
        EcomSalesDocUtils.DeleteVoucherSalesLines(Rec);
        EcomSalesDocUtils.DeleteVoucherLinks(Rec);
        EcomSalesDocUtils.DeleteMembershipLinks(Rec);
    end;
#endif

}
