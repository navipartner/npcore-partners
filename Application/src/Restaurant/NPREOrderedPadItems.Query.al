query 6014449 "NPR NPRE Ordered Pad Items"
{
    Access = Internal;
    Caption = 'Ordered Waiter Pad Items';

    elements
    {
        dataitem(Pad; "NPR NPRE Waiter Pad")
        {
            filter(PadId; SystemId) { }
            column(PadNo; "No.") { }
            dataitem(PadLine; "NPR NPRE Waiter Pad Line")
            {
                DataItemLink = "Waiter Pad No." = Pad."No.";
                SqlJoinType = InnerJoin;
                DataItemTableFilter = "Line Type" = const(Item), Quantity = filter(> 0);
                column(ItemNo; "No.") { }
                column(VariantCode; "Variant Code") { }
                column(UnitCode; "Unit of Measure Code") { }
                column(Description; Description) { }
                column(Quantity; Quantity) { }
                dataitem(Item; Item)
                {
                    DataItemLink = "No." = PadLine."No.";
                    SqlJoinType = LeftOuterJoin;
                    column(CategoryCode; "Item Category Code") { }
                }
            }
        }
    }
}
