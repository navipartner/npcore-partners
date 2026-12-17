table 6150758 "NPR DE POS Sale Fiskaly Trx"
{
    Access = Internal;
    Caption = 'DE POS Sale Fiskaly Transaction';
    DataClassification = CustomerContent;

    fields
    {
        field(1; "POS Sale SystemId"; Guid)
        {
            Caption = 'POS Sale SystemId';
            DataClassification = SystemMetadata;
        }
        field(2; "POS Unit No."; Code[10])
        {
            Caption = 'POS Unit No.';
            DataClassification = CustomerContent;
            TableRelation = "NPR POS Unit";
        }
        field(3; "Latest Revision"; Integer)
        {
            Caption = 'Latest Revision';
            DataClassification = CustomerContent;
        }
        field(4; "Park Requested"; Boolean)
        {
            Caption = 'Park Requested';
            DataClassification = CustomerContent;
        }
        field(5; "Fiskaly Transaction ID"; Guid)
        {
            Caption = 'Fiskaly Transaction ID';
            DataClassification = CustomerContent;
        }
        field(6; "Restart Pending"; Boolean)
        {
            Caption = 'Restart Pending';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(Key1; "POS Sale SystemId")
        {
            Clustered = true;
        }
        key(Key2; "POS Unit No.", "Park Requested")
        {
        }
    }
}
