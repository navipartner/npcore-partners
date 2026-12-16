table 6151013 "NPR NpRv Voucher"
{
    Caption = 'Retail Voucher';
    DataClassification = CustomerContent;
    DrillDownPageID = "NPR NpRv Vouchers";
    LookupPageID = "NPR NpRv Vouchers";

    fields
    {
        field(1; "No."; Code[20])
        {
            Caption = 'No.';
            DataClassification = CustomerContent;
        }
        field(5; "Voucher Type"; Code[20])
        {
            Caption = 'Voucher Type';
            DataClassification = CustomerContent;
            TableRelation = "NPR NpRv Voucher Type";

            trigger OnValidate()
            begin
                ValidateVoucherType();
            end;
        }
        field(10; Description; Text[50])
        {
            Caption = 'Description';
            DataClassification = CustomerContent;
        }
        field(15; "Reference No."; Text[50])
        {
            Caption = 'Reference No.';
            DataClassification = CustomerContent;
        }
        field(30; "Starting Date"; DateTime)
        {
            Caption = 'Starting Date';
            DataClassification = CustomerContent;
        }
        field(35; "Ending Date"; DateTime)
        {
            Caption = 'Ending Date';
            DataClassification = CustomerContent;
        }
        field(40; "No. Series"; Code[20])
        {
            Caption = 'No. Series';
            DataClassification = CustomerContent;
            TableRelation = "No. Series";
        }
        field(45; "Arch. No. Series"; Code[20])
        {
            Caption = 'Archivation No. Series';
            DataClassification = CustomerContent;
            TableRelation = "No. Series";
        }
        field(50; "Arch. No."; Code[20])
        {
            Caption = 'Archivation No.';
            DataClassification = CustomerContent;
        }
        field(55; "Account No."; Code[20])
        {
            Caption = 'Account No.';
            DataClassification = CustomerContent;
            TableRelation = "G/L Account" WHERE("Account Type" = CONST(Posting),
                                                 "Direct Posting" = CONST(true));
        }
        field(60; "Provision Account No."; Code[20])
        {
            Caption = 'Provision Account No.';
            DataClassification = CustomerContent;
            TableRelation = "G/L Account" WHERE("Account Type" = CONST(Posting),
                                                 "Direct Posting" = CONST(true));
        }
        field(62; "Allow Top-up"; Boolean)
        {
            Caption = 'Allow Top-up';
            DataClassification = CustomerContent;
        }
        field(63; "Print Object Type"; Enum "NPR Print Object Type")
        {
            Caption = 'Print Object Type';
            DataClassification = CustomerContent;
            InitValue = Template;

            trigger OnValidate()
            var
                VoucherType: Record "NPR NpRv Voucher Type";
                NewNpRvPrintExp: Codeunit "NPR New NpRv Print Exp.";
                ModulePayDefault: Codeunit "NPR NpRv Module Pay.: Default";
                ModulePayPartial: Codeunit "NPR NpRv Module Pay. - Partial";
                TemplateNotAllowedErr: Label 'Template printing cannot be selected because the New NpRv Print Experience feature is enabled.';
            begin
                if (Rec."Print Object Type" <> Rec."Print Object Type"::Template) or not NewNpRvPrintExp.IsFeatureEnabled() then
                    exit;
                if not VoucherType.Get(Rec."Voucher Type") then
                    exit;
                if VoucherType."Apply Payment Module" in [ModulePayDefault.ModuleCode(), ModulePayPartial.ModuleCode()] then
                    Error(TemplateNotAllowedErr);
            end;
        }
        field(64; "Print Object ID"; Integer)
        {
            Caption = 'Print Object ID';
            DataClassification = CustomerContent;
            TableRelation = IF ("Print Object Type" = CONST(Codeunit)) AllObjWithCaption."Object ID" WHERE("Object Type" = CONST(Codeunit)) ELSE
            IF ("Print Object Type" = CONST(Report)) AllObjWithCaption."Object ID" WHERE("Object Type" = CONST(Report));
            BlankZero = true;
        }
        field(65; "Print Template Code"; Code[20])
        {
            Caption = 'Print Template Code';
            DataClassification = CustomerContent;
            TableRelation = "NPR RP Template Header" WHERE("Table ID" = CONST(6151013));
        }
        field(70; Open; Boolean)
        {
            CalcFormula = Max("NPR NpRv Voucher Entry".Open WHERE("Voucher No." = FIELD("No.")));
            Caption = 'Open';
            Editable = false;
            FieldClass = FlowField;
        }
        field(75; Amount; Decimal)
        {
            CalcFormula = Sum("NPR NpRv Voucher Entry"."Remaining Amount" WHERE("Voucher No." = FIELD("No.")));
            Caption = 'Amount';
            DecimalPlaces = 2 : 2;
            Editable = false;
            FieldClass = FlowField;
        }
        field(76; "Initial Amount"; Decimal)
        {
            CalcFormula = Sum("NPR NpRv Voucher Entry".Amount WHERE("Voucher No." = FIELD("No."),
                                                                 "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher" | "Top-up" | "Partner Top-up")));
            Caption = 'Initial Amount';
            Editable = false;
            FieldClass = FlowField;
        }
        field(77; "Reserved Amount"; Decimal)
        {
            CalcFormula = Sum("NPR NpRv Sales Line".Amount WHERE("Voucher No." = FIELD("No."),
                                                                Type = FILTER(Payment),
                                                                "Reservation Line Id" = field("Reservation Line Id Filter"),
                                                                Posted = const(false)));
            Caption = 'Reserved Amount';
            Editable = false;
            FieldClass = FlowField;
        }
        field(80; "In-use Quantity"; Integer)
        {
            CalcFormula = Count("NPR NpRv Sales Line" WHERE(Type = CONST(Payment),
                                                         "Voucher No." = FIELD("No.")));
            Caption = 'In-use Quantity';
            Editable = false;
            FieldClass = FlowField;
        }
        field(90; "E-mail Template Code"; Code[20])
        {
            Caption = 'E-mail Template Code';
            DataClassification = CustomerContent;
            TableRelation = "NPR E-mail Template Header" WHERE("Table No." = CONST(6151013));
        }
        field(91; "E-mail Template Id"; Code[20])
        {
            Caption = 'E-mail Template Id';
            DataClassification = CustomerContent;
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
            TableRelation = "NPR NPEmailTemplate" where(DataProvider = const("NPR DynTemplateDataProvider"::VOUCHER_EMAIL));
#endif            
        }
        field(95; "SMS Template Code"; Code[10])
        {
            Caption = 'SMS Template Code';
            DataClassification = CustomerContent;
            TableRelation = "NPR SMS Template Header" WHERE("Table No." = CONST(6151013));
        }
        field(100; "Send Voucher Module"; Code[20])
        {
            CalcFormula = Lookup("NPR NpRv Voucher Type"."Send Voucher Module" WHERE(Code = FIELD("Voucher Type")));
            Caption = 'Send Voucher Module';
            Editable = false;
            FieldClass = FlowField;
        }
        field(103; "Send via Print"; Boolean)
        {
            Caption = 'Send via Print';
            DataClassification = CustomerContent;
        }
        field(105; "Send via E-mail"; Boolean)
        {
            Caption = 'Send via E-mail';
            DataClassification = CustomerContent;
        }
        field(107; "Send via SMS"; Boolean)
        {
            Caption = 'Send via SMS';
            DataClassification = CustomerContent;
        }
        field(110; "Validate Voucher Module"; Code[20])
        {
            CalcFormula = Lookup("NPR NpRv Voucher Type"."Validate Voucher Module" WHERE(Code = FIELD("Voucher Type")));
            Caption = 'Validate Voucher Module';
            Editable = false;
            FieldClass = FlowField;
        }
        field(120; "Apply Payment Module"; Code[20])
        {
            CalcFormula = Lookup("NPR NpRv Voucher Type"."Apply Payment Module" WHERE(Code = FIELD("Voucher Type")));
            Caption = 'Apply Payment Module';
            Editable = false;
            FieldClass = FlowField;
        }
        field(130; "Voucher Type Description"; Text[50])
        {
            CalcFormula = Lookup("NPR NpRv Voucher Type".Description WHERE(Code = FIELD("Voucher Type")));
            Caption = 'Voucher Type Description';
            Editable = false;
            FieldClass = FlowField;
        }
        field(200; "Customer No."; Code[20])
        {
            Caption = 'Customer No.';
            DataClassification = CustomerContent;
            TableRelation = Customer;

            trigger OnValidate()
            begin
                UpdateContactInfo();
            end;
        }
        field(205; "Contact No."; Code[20])
        {
            Caption = 'Contact No.';
            DataClassification = CustomerContent;
            TableRelation = Contact;

            trigger OnLookup()
            var
                Cont: Record Contact;
                ContBusinessRelation: Record "Contact Business Relation";
            begin
                if "Customer No." <> '' then
                    if Cont.Get("Contact No.") then
                        Cont.SetRange("Company No.", Cont."Company No.")
                    else begin
                        ContBusinessRelation.SetCurrentKey("Link to Table", "No.");
                        ContBusinessRelation.SetRange("Link to Table", ContBusinessRelation."Link to Table"::Customer);
                        ContBusinessRelation.SetRange("No.", "Customer No.");
                        if ContBusinessRelation.FindFirst() then
                            Cont.SetRange("Company No.", ContBusinessRelation."Contact No.")
                        else
                            Cont.SetRange("No.", '');
                    end;

                if "Contact No." <> '' then
                    if Cont.Get("Contact No.") then;
                if PAGE.RunModal(0, Cont) <> ACTION::LookupOK then
                    exit;

                xRec := Rec;
                Validate("Contact No.", Cont."No.");
            end;

            trigger OnValidate()
            var
                Cont: Record Contact;
                ContBusinessRelation: Record "Contact Business Relation";
                Cust: Record Customer;
            begin
                if ("Contact No." <> '') and Cont.Get("Contact No.") and (Cont."Company No." <> '') then begin
                    ContBusinessRelation.SetRange("Contact No.", Cont."Company No.");
                    ContBusinessRelation.SetRange("Link to Table", ContBusinessRelation."Link to Table"::Customer);
                    ContBusinessRelation.SetFilter("No.", '<>%1', '');
                    if ContBusinessRelation.FindFirst() and Cust.Get(ContBusinessRelation."No.") then
                        "Customer No." := Cust."No.";
                end;

                UpdateContactInfo();
            end;
        }
        field(210; Name; Text[100])
        {
            Caption = 'Name';
            DataClassification = CustomerContent;
            TableRelation = Customer;
            ValidateTableRelation = false;
        }
        field(215; "Name 2"; Text[50])
        {
            Caption = 'Name 2';
            DataClassification = CustomerContent;
        }
        field(220; Address; Text[100])
        {
            Caption = 'Address';
            DataClassification = CustomerContent;
        }
        field(225; "Address 2"; Text[50])
        {
            Caption = 'Address 2';
            DataClassification = CustomerContent;
        }
        field(230; "Post Code"; Code[20])
        {
            Caption = 'Post Code';
            DataClassification = CustomerContent;
            TableRelation = IF ("Country/Region Code" = CONST('')) "Post Code"
            ELSE
            IF ("Country/Region Code" = FILTER(<> '')) "Post Code" WHERE("Country/Region Code" = FIELD("Country/Region Code"));

            ValidateTableRelation = false;

            trigger OnValidate()
            var
                PostCode: Record "Post Code";
            begin
                PostCode.ValidatePostCode(
                  City, "Post Code", County, "Country/Region Code", (CurrFieldNo <> 0) and GuiAllowed);
            end;
        }
        field(235; City; Text[30])
        {
            Caption = 'City';
            DataClassification = CustomerContent;
            TableRelation = IF ("Country/Region Code" = CONST('')) "Post Code".City
            ELSE
            IF ("Country/Region Code" = FILTER(<> '')) "Post Code".City WHERE("Country/Region Code" = FIELD("Country/Region Code"));

            ValidateTableRelation = false;

            trigger OnValidate()
            var
                PostCode: Record "Post Code";
            begin
                PostCode.ValidateCity(
                  City, "Post Code", County, "Country/Region Code", (CurrFieldNo <> 0) and GuiAllowed);
            end;
        }
        field(240; County; Text[30])
        {
            Caption = 'County';
            DataClassification = CustomerContent;
        }
        field(245; "Country/Region Code"; Code[10])
        {
            Caption = 'Country/Region Code';
            DataClassification = CustomerContent;
            TableRelation = "Country/Region";
        }
        field(255; "E-mail"; Text[80])
        {
            Caption = 'E-mail';
            DataClassification = CustomerContent;
        }
        field(260; "Phone No."; Text[30])
        {
            Caption = 'Phone No.';
            DataClassification = CustomerContent;
        }
        field(270; "Language Code"; Code[10])
        {
            Caption = 'Language Code';
            DataClassification = CustomerContent;
            TableRelation = Language;
        }
        field(300; "Voucher Message"; Text[250])
        {
            Caption = 'Voucher Message';
            DataClassification = CustomerContent;
        }
        field(305; Barcode; BLOB)
        {
            Caption = 'Barcode';
            DataClassification = CustomerContent;
            SubType = Bitmap;
            ObsoleteState = Removed;
            ObsoleteTag = '2023-06-28';
            ObsoleteReason = 'Use Media instead of Blob type.';
        }
        field(306; "Barcode Image"; Media)
        {
            Caption = 'Barcode';
            DataClassification = CustomerContent;
            ObsoleteState = Pending;
            ObsoleteTag = '2023-06-28';
            ObsoleteReason = 'We don''t need to store barcode image.';
        }
        field(400; "Reservation Line Id Filter"; Guid)
        {
            Caption = 'Reservation Line Id Filter';
            FieldClass = FlowFilter;
        }
        field(405; "Document Source Filter"; Option)
        {
            Caption = 'Document Source Filter';
            OptionCaption = 'POS,Sales Document,Payment Line,POS Quote';
            OptionMembers = POS,"Sales Document","Payment Line","POS Quote";
            FieldClass = FlowFilter;
        }
#if not BC17
        field(460; "Spfy Send from Shopify"; Boolean)
        {
            Caption = 'Send from Shopify';
            DataClassification = CustomerContent;
        }
        field(470; "Spfy Send on"; DateTime)
        {
            Caption = 'Send on Date-Time';
            DataClassification = CustomerContent;
        }
        field(480; "Spfy Liquid Template Suffix"; Text[20])
        {
            Caption = 'Shopify Liquid Template Suffix';
            DataClassification = CustomerContent;
        }
        field(490; "Spfy Recipient E-mail"; Text[80])
        {
            Caption = 'Recipient E-mail';
            DataClassification = CustomerContent;
        }
        field(500; "Spfy Recipient Name"; Text[150])
        {
            Caption = 'Recipient Name';
            DataClassification = CustomerContent;
        }
#endif
        field(1000; "Issue Date"; Date)
        {
            CalcFormula = Min("NPR NpRv Voucher Entry"."Posting Date" WHERE("Voucher No." = FIELD("No."),
                                                                         "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue Date';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1005; "Issue Register No."; Code[10])
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."Register No." WHERE("Voucher No." = FIELD("No."),
                                                                         "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue POS Unit No.';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1007; "Issue Document Type"; Option)
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."Document Type" WHERE("Voucher No." = FIELD("No."),
                                                                          "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue Document Type';
            Editable = false;
            FieldClass = FlowField;
            OptionCaption = 'POS Entry,Invoice,Credit Memo';
            OptionMembers = "Audit Roll",Invoice,"Credit Memo";
        }
        field(1010; "Issue Document No."; Code[20])
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."Document No." WHERE("Voucher No." = FIELD("No."),
                                                                         "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue Document No.';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1013; "Issue External Document No."; Code[50])
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."External Document No." WHERE("Voucher No." = FIELD("No."),
                                                                                  "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue External Document No.';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1015; "Issue User ID"; Code[50])
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."User ID" WHERE("Voucher No." = FIELD("No."),
                                                                    "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue User ID';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1020; "Issue Partner Code"; Code[20])
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."Partner Code" WHERE("Voucher No." = FIELD("No."),
                                                                         "Entry Type" = FILTER("Issue Voucher" | "Partner Issue Voucher")));
            Caption = 'Issue Partner Code';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1025; "Partner Clearing"; Boolean)
        {
            CalcFormula = Max("NPR NpRv Voucher Entry"."Partner Clearing" WHERE("Voucher No." = FIELD("No.")));
            Caption = 'Partner Clearing';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1030; "No. Send"; Integer)
        {
            CalcFormula = Count("NPR NpRv Sending Log" WHERE("Voucher No." = FIELD("No."),
                                                          "Error during Send" = CONST(false)));
            Caption = 'No. Send';
            Editable = false;
            FieldClass = FlowField;
        }
        field(1100; "Disabled for Web Service"; Boolean)
        {
            Caption = 'Disabled for Web Service';
            DataClassification = CustomerContent;
        }
        field(1110; Comment; Text[250])
        {
            Caption = 'Comment';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(Key1; "No.")
        {
        }
        key(Key2; "Voucher Type")
        {
        }
        key(Key3; "Reference No.")
        {
        }
        key(RowVersion; SystemRowVersion) { }   // rowversion polling (generic — shared across integrations)
    }

    trigger OnDelete()
    var
        NpRvVoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        CalcFields(Open);
        TestField(Open, false);

        NpRvVoucherEntry.SetRange("Voucher No.", "No.");
        if not NpRvVoucherEntry.IsEmpty() then
            NpRvVoucherEntry.DeleteAll();
    end;

    trigger OnInsert()
    var
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        TestField("Voucher Type");
        NpRvVoucherMgt.CheckVoucherTypeQty("Voucher Type");
        TestVoucherNo();
        TestReferenceNo();
    end;

    trigger OnModify()
    begin
        TestField("Voucher Type");
        TestReferenceNo();
    end;

    local procedure AssignVoucherNo()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22 or BC23)
        Voucher2: Record "NPR NpRv Voucher";
        NoSeries: Codeunit "No. Series";
#else
        NoSeriesMgt: Codeunit NoSeriesManagement;
#endif
    begin
        if "No." <> '' then
            exit;
        if "No. Series" = '' then begin
            VoucherType.Get("Voucher Type");
            VoucherType.TestField("No. Series");
            "No. Series" := VoucherType."No. Series";
        end;
#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22 or BC23)
        if NoSeries.AreRelated("No. Series", xRec."No. Series") then
            "No. Series" := xRec."No. Series";
        "No." := NoSeries.GetNextNo("No. Series");
        Voucher2.ReadIsolation := IsolationLevel::ReadUncommitted;
        Voucher2.SetLoadFields("No.");
        while Voucher2.Get("No.") do
            "No." := NoSeries.GetNextNo("No. Series");
#else
        NoSeriesMgt.InitSeries("No. Series", xRec."No. Series", 0D, "No.", "No. Series");
#endif
    end;

    internal procedure TestVoucherNo()
    begin
        AssignVoucherNo();
        TestField("No.");
    end;

    local procedure InitReferenceNo()
    var
        VoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        ReferenceNo: Text;
        ReferenceNoErr: Label 'Generated Reference Number for Voucher Type %1 is too long. Please check setup or contact administrator.', Comment = '%1 = Voucher type';
    begin
        ReferenceNo := VoucherMgt.GenerateReferenceNo(Rec);
        if StrLen(ReferenceNo) > MaxStrLen("Reference No.") then
            Error(ReferenceNoErr, Rec."Voucher Type");
        "Reference No." := CopyStr(ReferenceNo, 1, MaxStrLen("Reference No."));
    end;

    internal procedure TestReferenceNo()
    var
        VoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        ReferenceAlreadyUsedErr: Label 'Reference No. %1 is already used.', Comment = '%1 = Reference no.';
    begin
        if "Reference No." = '' then
            InitReferenceNo();


        if not VoucherMgt.CheckReferenceNoHasNotBeenUsedBefore("No.", "Reference No.") then
            Error(ReferenceAlreadyUsedErr, "Reference No.");
    end;

    local procedure UpdateContactInfo()
    var
        Cust: Record Customer;
        Cont: Record Contact;
    begin
        if "Contact No." <> '' then begin
            Cont.Get("Contact No.");
            Name := Cont.Name;
            "Name 2" := Cont."Name 2";
            Address := Cont.Address;
            "Address 2" := Cont."Address 2";
            City := Cont.City;
            "Post Code" := Cont."Post Code";
            County := Cont.County;
            "Country/Region Code" := Cont."Country/Region Code";
            "E-mail" := Cont."E-Mail";
            "Phone No." := Cont."Phone No.";
            "Language Code" := Cont."Language Code";
            exit;
        end;

        if "Customer No." <> '' then begin
            Cust.Get("Customer No.");
            Name := Cust.Name;
            "Name 2" := Cust."Name 2";
            Address := Cust.Address;
            "Address 2" := Cust."Address 2";
            City := Cust.City;
            "Post Code" := Cust."Post Code";
            County := Cust.County;
            "Country/Region Code" := Cust."Country/Region Code";
            "E-mail" := Cust."E-Mail";
            "Phone No." := Cust."Phone No.";
            "Language Code" := Cust."Language Code";
            exit;
        end;
    end;

    internal procedure UpdateIsSendViaEmail()
    begin
#if BC17
        if not ("Send via Print" or "Send via SMS") and ("E-mail" <> '') then
#else        
        if not ("Send via Print" or "Send via SMS" or "Spfy Send from Shopify") and ("E-mail" <> '') then
#endif
            "Send via E-mail" := true;
    end;

    local procedure ValidateVoucherType()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        TimeZoneMgt: Codeunit "NPR Time Zone Mgt.";
    begin
        VoucherType.Get("Voucher Type");
        Description := VoucherType.Description;

        if "Starting Date" = 0DT then begin
            "Starting Date" := VoucherType."Starting Date";
            if "Starting Date" = 0DT then
                "Starting Date" := TimeZoneMgt.GetStartOfLocalToday();
        end;

        "Ending Date" := VoucherType."Ending Date";
        if ((Format(VoucherType."Valid Period") <> '') and ("Ending Date" = 0DT)) then
            "Ending Date" := TimeZoneMgt.CalcLocalDateTime(VoucherType."Valid Period", "Starting Date");

        "No. Series" := VoucherType."No. Series";
        "Arch. No. Series" := VoucherType."Arch. No. Series";
        "Print Object Type" := VoucherType."Print Object Type";
        "Print Object ID" := VoucherType."Print Object ID";
        "Print Template Code" := VoucherType."Print Template Code";
        "E-mail Template Code" := VoucherType."E-mail Template Code";
        "E-mail Template Id" := VoucherType."E-mail Template Id";
        "SMS Template Code" := VoucherType."SMS Template Code";
        "Account No." := VoucherType."Account No.";
        "Voucher Message" := VoucherType."Voucher Message";
        "Allow Top-up" := VoucherType."Allow Top-up";
    end;

    procedure CalcInUseQty() InUseQty: Integer
    begin
        CalcFields("In-use Quantity");
        exit("In-use Quantity");
    end;

    procedure CalcAvailableAmount(): Decimal
    var
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        NpRvModuleMgt: Codeunit "NPR NpRv Module Mgt.";
        AvailableAmount: Decimal;
        Handled: Boolean;
    begin
        if NpRvVoucherMgt.VoucherReservationByAmountFeatureEnabled() then begin
            NpRvModuleMgt.OnRunCalcAvailableVoucherAmount("Reference No.", "Voucher Type", AvailableAmount, Handled);
            if Handled then
                exit(AvailableAmount);

            CalcFields(Amount, "Reserved Amount");
            exit(Amount - "Reserved Amount");
        end;

        CalcFields(Amount);
        exit(Amount);
    end;
}
