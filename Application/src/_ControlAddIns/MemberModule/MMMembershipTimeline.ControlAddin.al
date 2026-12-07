controladdin "NPR MMMembershipTimeline"
{
    Scripts =
        'src/_ControlAddIns/TicketModule/Scripts/vue_global_prod.js',
        'src/_ControlAddIns/MemberModule/Scripts/membershipTimeline.js';

    StartupScript = 'src/_ControlAddIns/MemberModule/Scripts/startup.js';

    StyleSheets = 'src/_ControlAddIns/MemberModule/Stylesheets/membershipTimeline.css';

    RequestedHeight = 800;
    MinimumHeight = 400;
    MinimumWidth = 700;

    HorizontalStretch = true;
    VerticalStretch = true;
    HorizontalShrink = true;
    VerticalShrink = true;

    event OnControlReady();
    event OnRequestData();

    procedure SetContext(ContextJson: Text);
    procedure SetTimelineData(PayloadJson: Text);
}
