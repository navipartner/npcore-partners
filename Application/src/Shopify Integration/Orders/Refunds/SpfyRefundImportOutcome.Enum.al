enum 6059816 "NPR Spfy Refund Import Outcome"
{
    Access = Internal;
    Extensible = false;
    Caption = 'Shopify Refund Import Outcome';

    value(0; " ") { Caption = ' '; }
    value(1; "Already Posted") { Caption = 'Already Posted'; }
    value(2; "Draft Reused") { Caption = 'Draft Reused'; }
    value(3; "Draft Adopted") { Caption = 'Draft Adopted'; }
    value(4; "Draft Built") { Caption = 'Draft Built'; }
    value(5; Waiting) { Caption = 'Waiting'; }
    value(6; "Nothing to Credit") { Caption = 'Nothing to Credit'; }
}
