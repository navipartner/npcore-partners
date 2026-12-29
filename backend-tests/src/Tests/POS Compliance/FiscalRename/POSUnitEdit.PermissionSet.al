permissionset 85004 "NPR POS Unit Edit"
{
    Access = Internal;
    Assignable = true;
    Caption = 'POS Unit Edit', Locked = true;
    Permissions = tabledata "NPR POS Audit Profile" = R,
                  tabledata "NPR POS Unit" = RIMD;
}
