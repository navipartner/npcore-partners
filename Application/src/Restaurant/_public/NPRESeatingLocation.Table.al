table 6150666 "NPR NPRE Seating Location"
{
    Caption = 'Seating Location';
    DataClassification = CustomerContent;
    DrillDownPageID = "NPR NPRE Seating Location";
    LookupPageID = "NPR NPRE Seating Location";

    fields
    {
        field(1; "Code"; Code[10])
        {
            Caption = 'Code';
            DataClassification = CustomerContent;
        }
        field(2; Description; Text[50])
        {
            Caption = 'Description';
            DataClassification = CustomerContent;
        }
        field(3; "Restaurant Code"; Code[20])
        {
            Caption = 'Restaurant Code';
            DataClassification = CustomerContent;
            TableRelation = "NPR NPRE Restaurant";
        }
        field(10; Seatings; Integer)
        {
            CalcFormula = Count("NPR NPRE Seating" WHERE("Seating Location" = FIELD(Code)));
            Caption = 'Seatings';
            FieldClass = FlowField;
        }
        field(11; Seats; Integer)
        {
            CalcFormula = Sum("NPR NPRE Seating".Capacity WHERE("Seating Location" = FIELD(Code)));
            Caption = 'Seats';
            FieldClass = FlowField;
        }
        field(20; "POS Store"; Code[10])
        {
            Caption = 'POS Store';
            DataClassification = CustomerContent;
            TableRelation = "NPR POS Store".Code;
        }
        field(30; "Auto Send Kitchen Order"; Enum "NPR NPRE Auto Send Kitch.Order")
        {
            Caption = 'Auto Send Kitchen Order';
            DataClassification = CustomerContent;
        }
        field(31; "Resend All On New Lines"; Enum "NPR NPRE Send All on New Lines")
        {
            Caption = 'Resend All On New Lines';
            DataClassification = CustomerContent;
        }
        field(40; "Send by Print Category"; Boolean)
        {
            Caption = 'Send by Print Category';
            DataClassification = CustomerContent;
        }
        field(50; "Default Number of Guests"; Enum "NPR NPRE Default No. of Guests")
        {
            Caption = 'Default Number of Guests';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(Key1; "Code") { }
        key(Key2; "Restaurant Code") { }
    }

    internal procedure GetLayoutComponents() Components: JsonArray
    var
        Layout: Record "NPR NPRE Location Layout";
        Seating: Record "NPR NPRE Seating";
        TempSeating: Record "NPR NPRE Seating" temporary;
    begin
        Seating.SetRange("Seating Location", Code);
        if Seating.FindSet() then
            repeat
                TempSeating := Seating;
                TempSeating.Insert();
            until Seating.Next() = 0;

        Layout.SetRange("Seating Location", Code);
        if Layout.FindSet() then
            repeat
                if Layout.Type <> 'table' then
                    Components.Add(LayoutComponent(Layout, Seating))
                else
                    if TempSeating.Get(Layout.Code) then begin
                        Components.Add(LayoutComponent(Layout, TempSeating));
                        TempSeating.Delete();
                    end;
            until Layout.Next() = 0;

        if TempSeating.FindSet() then
            repeat
                if not Layout.Get(TempSeating.Code) then begin
                    Clear(Layout);
                    Layout.Code := TempSeating.Code;
                    Layout.Type := 'table';
                end;
                Components.Add(LayoutComponent(Layout, TempSeating));
            until TempSeating.Next() = 0;
    end;

    local procedure LayoutComponent(Layout: Record "NPR NPRE Location Layout"; Seating: Record "NPR NPRE Seating") Component: JsonObject
    var
        Properties: JsonObject;
        ChairsToken: JsonToken;
        Chairs: JsonObject;
        PropertiesStream: InStream;
        PropertiesText: Text;
    begin
        Component.Add('id', Layout.Code);
        Component.Add('type', Layout.Type);
        if Layout.Type = 'table' then begin
            Component.Add('seatingNo', Seating."Seating No.");
            Component.Add('caption', Seating.Description);
        end else begin
            Component.Add('seatingNo', Layout."Seating No.");
            Component.Add('caption', Layout.Description);
        end;
        if not Layout."Frontend Properties".HasValue() then
            exit;

        Layout.CalcFields("Frontend Properties");
        Layout."Frontend Properties".CreateInStream(PropertiesStream);
        PropertiesStream.Read(PropertiesText);
        if not Properties.ReadFrom(PropertiesText) then begin
            Component.Add('properties', PropertiesText);
            exit;
        end;
        if (Layout.Type = 'table') and Properties.Get('chairs', ChairsToken) then
            if ChairsToken.IsObject() then begin
                Chairs := ChairsToken.AsObject();
                if not Chairs.Replace('count', Seating.Capacity) then
                    Chairs.Add('count', Seating.Capacity);
                if not Chairs.Replace('min', Seating."Min Party Size") then
                    Chairs.Add('min', Seating."Min Party Size");
                if not Chairs.Replace('max', Seating."Max Party Size") then
                    Chairs.Add('max', Seating."Max Party Size");
            end;
        Component.Add('properties', Properties);
    end;

    internal procedure GetNonBlockedSeatings(var NonBlockedSeatings: Dictionary of [Code[20], Text]; SeatingCode: Code[20])
    var
        Seating: Record "NPR NPRE Seating";
    begin
        Clear(NonBlockedSeatings);
        Seating.SetRange("Seating Location", Code);
        Seating.SetRange(Blocked, false);
        if SeatingCode <> '' then
            Seating.SetRange(Code, SeatingCode);
        Seating.SetLoadFields(Description, "Seating No.");
        if Seating.FindSet() then
            repeat
                if Seating.Description <> '' then
                    NonBlockedSeatings.Add(Seating.Code, Seating.Description)
                else
                    NonBlockedSeatings.Add(Seating.Code, Seating."Seating No.");
            until Seating.Next() = 0;
    end;
}
