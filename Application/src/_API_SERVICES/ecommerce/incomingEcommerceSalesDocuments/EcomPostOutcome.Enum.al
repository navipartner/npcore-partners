enum 6059823 "NPR Ecom Post Outcome"
{
    Access = Internal;
    Extensible = false;

    value(1; NothingToRecord)
    {
        Caption = 'Nothing to Record', Locked = true;
    }
    value(2; Posted)
    {
        Caption = 'Posted', Locked = true;
    }
    value(3; Failed)
    {
        Caption = 'Failed', Locked = true;
    }
    value(4; FollowUpFailed)
    {
        Caption = 'Follow-up Failed', Locked = true;
    }
    value(5; PersistFailed)
    {
        Caption = 'Persist Failed', Locked = true;
    }
}
