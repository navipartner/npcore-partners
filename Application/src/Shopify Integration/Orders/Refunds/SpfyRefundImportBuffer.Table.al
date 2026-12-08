table 6060072 "NPR Spfy Refund Import Buffer"
{
    Access = Internal;
    Caption = 'Shopify Refund Import Buffer';
    TableType = Temporary;
    DataClassification = CustomerContent;

    fields
    {
        field(1; "Shopify Store Code"; Code[20]) { Caption = 'Shopify Store Code'; DataClassification = CustomerContent; }
        field(2; "Source Doc. Type"; Enum "NPR Spfy Legacy Return Source") { Caption = 'Source Doc. Type'; DataClassification = CustomerContent; }
        field(3; "Source Doc. ID"; Text[30]) { Caption = 'Source Doc. ID'; DataClassification = CustomerContent; }
        field(10; "Source Doc. Name"; Text[50]) { Caption = 'Source Doc. Name'; DataClassification = CustomerContent; }
        field(20; "Order Id"; Text[30]) { Caption = 'Shopify Order Id'; DataClassification = CustomerContent; }
        field(30; "Order No."; Text[50]) { Caption = 'Shopify Order No.'; DataClassification = CustomerContent; }
        field(40; "Sales Header Doc. No."; Code[20]) { Caption = 'Sales Return Order No.'; DataClassification = CustomerContent; }
        field(100; Outcome; Enum "NPR Spfy Refund Import Outcome") { Caption = 'Outcome'; DataClassification = CustomerContent; }
        field(110; "Outcome Message"; Text[2048]) { Caption = 'Outcome Message'; DataClassification = CustomerContent; }
        field(120; "Posted Doc. No."; Code[20]) { Caption = 'Posted Document No.'; DataClassification = CustomerContent; }
        field(130; "Location Fallback Used"; Boolean) { Caption = 'Location Fallback Used'; DataClassification = CustomerContent; }
        field(140; "Not Restocked"; Boolean) { Caption = 'Not Restocked'; DataClassification = CustomerContent; }
        field(150; "Detail Derived"; Boolean) { Caption = 'Detail Derived'; DataClassification = CustomerContent; }
        field(160; "Order Closed At"; DateTime) { Caption = 'Order Closed At'; DataClassification = CustomerContent; }
        field(170; "Order Cancelled"; Boolean) { Caption = 'Order Cancelled'; DataClassification = CustomerContent; }
    }

    keys
    {
        key(PK; "Shopify Store Code", "Source Doc. Type", "Source Doc. ID") { Clustered = true; }
    }
}
