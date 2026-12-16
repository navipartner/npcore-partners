pageextension 6014469 "NPR Entra App Time Zone Card" extends "AAD Application Card"
{
    layout
    {
        addafter("Contact Information")
        {
            field("NPR Time Zone Id"; Rec."NPR Time Zone Id")
            {
                ToolTip = 'Specifies the time zone of web service requests authenticated by this Microsoft Entra application. Business Central uses it for local dates and times, and sends it in the x-npr-bc-time-zone header of NP API responses. Leave blank to use the time zone of the NaviPartner API key, else the session time zone.';
                ApplicationArea = NPRRetail;

                trigger OnAssistEdit()
                var
                    TimeZoneSelection: Codeunit "Time Zone Selection";
                    TimeZoneId: Text[180];
                begin
                    TimeZoneId := Rec."NPR Time Zone Id";
                    if TimeZoneSelection.LookupTimeZone(TimeZoneId) then
                        Rec.Validate("NPR Time Zone Id", TimeZoneId);
                end;
            }
        }
    }
}
