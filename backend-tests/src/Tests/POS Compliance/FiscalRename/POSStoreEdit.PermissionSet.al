permissionset 85005 "NPR POS Store Edit"
{
    Access = Internal;
    Assignable = true;
    Caption = 'POS Store Edit', Locked = true;
    Permissions = tabledata "NPR BE POS Audit Log Aux. Info" = R,
                  tabledata "NPR BG SIS POS Audit Log Aux." = R,
                  tabledata "NPR IT POS Audit Log Aux Info" = R,
                  tabledata "NPR POS Store" = RIMD;
}
