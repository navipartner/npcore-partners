#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
page 6150967 "NPR NPRERestBackgroundFactBox"
{
    Extensible = False;
    Caption = 'Restaurant Background (Obsolete)';
    PageType = CardPart;
    UsageCategory = None;
    SourceTable = "NPR NPRE Restaurant";
    ObsoleteState = Pending;
    ObsoleteTag = '2026-11-25';
    ObsoleteReason = 'Restaurant branding is managed in the self-service portal.';

    layout
    {
        area(content)
        {
        }
    }
}
#endif
