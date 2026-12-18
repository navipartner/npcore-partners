codeunit 6184921 "NPR NPRE Restaurant API"
{
    Access = Public;

    procedure GetRestaurantCode(Setup: Codeunit "NPR POS Setup"): Code[20]
    begin
        exit(Setup.RestaurantCode());
    end;

    /// <summary>Returns the sale-end auto-save setting for the seating, or the POS restaurant
    /// when the seating is blank. Item routing and payment state are not evaluated.</summary>
    procedure IsWaiterPadAutoSaveEnabled(SeatingCode: Code[20]; Setup: Codeunit "NPR POS Setup"): Boolean
    var
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        SetupProxy: Codeunit "NPR NPRE Restaur. Setup Proxy";
    begin
        if RestaurantSetup.IsEmpty() then
            exit(false);

        if SeatingCode <> '' then
            SetupProxy.SetSeating(SeatingCode)
        else
            SetupProxy.SetRestaurant(Setup.RestaurantCode());
        SetupProxy.GetServiceFlowProfile(ServiceFlowProfile);
        exit(ServiceFlowProfile."AutoSave to W/Pad on Sale End");
    end;

    /// <summary>Returns codes and captions for both free and occupied tables at the location.
    /// Blocked tables are excluded. Pass a blank SeatingCode to return all matching tables.</summary>
    procedure GetNonBlockedSeatings(Location: Record "NPR NPRE Seating Location"; var NonBlockedSeatings: Dictionary of [Code[20], Text]; SeatingCode: Code[20])
    begin
        Location.GetNonBlockedSeatings(NonBlockedSeatings, SeatingCode);
    end;

    /// <summary>Returns layout components with current seating capacities. The optional properties
    /// value is an object, or the original text if the stored value cannot be read as an object.</summary>
    procedure GetLayoutComponents(Location: Record "NPR NPRE Seating Location"): JsonArray
    begin
        exit(Location.GetLayoutComponents());
    end;

    /// <summary>Creates a waiter pad for the seating with zero guests.
    /// Set "NPRE Pre-Set Waiter Pad No." on the POS sale to the new pad number before calling SaveSelectedSaleLines.</summary>
    procedure CreateWaiterPad(SeatingCode: Code[20]; AssignedWaiterCode: Code[20]; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        WaiterPadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
        CustomerDetails: Dictionary of [Text, Text];
    begin
        WaiterPadMgt.CreateNewWaiterPad(SeatingCode, 0, AssignedWaiterCode, CustomerDetails, WaiterPad);
    end;

    procedure HasWaiterPadLines(WaiterPad: Record "NPR NPRE Waiter Pad"): Boolean
    var
        PadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        PadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        exit(not PadLine.IsEmpty());
    end;

    /// <summary>Synchronizes positive item quantities and attached comments by POS line SystemId.
    /// The pad must be open, assigned to this sale and have no billed items. An empty selection
    /// removes previous selections. The POS basket is preserved. Kitchen dispatch is separate.</summary>
    /// <remarks>Before End Sale, resynchronize changed items and omit deleted lines, zero quantities and returns.
    /// A deleted POS line has no posted line to trigger cleanup. Call this method again after deletion,
    /// passing an empty dictionary if no selected items remain.
    /// Keep the unit of measure and its conversion factor unchanged on selected lines.
    /// To change units on an unsent item, remove it from the selection and save before changing units.
    /// Keep the sale on one pad and prevent full-basket transfers until payment or cancellation.
    /// Check IsWaiterPadAutoSaveEnabled before saving a selection and before payment.
    /// Sale-end auto-save transfers the full basket and can overwrite a partial selection.
    /// This method does not send kitchen orders. If kitchen tickets are required, the caller
    /// must print changes and cancellations through its own integration before End Sale.
    /// The KDS fallback for zero quantities and returns does not print cancellation tickets.</remarks>
    [CommitBehavior(CommitBehavior::Ignore)]
    procedure SaveSelectedSaleLines(WaiterPad: Record "NPR NPRE Waiter Pad"; SalePOS: Record "NPR POS Sale"; SelectedQuantities: Dictionary of [Guid, Decimal])
    var
        PadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        PadPOSMgt.SyncSelectedSaleLines(SalePOS, WaiterPad, SelectedQuantities);
    end;

    /// <summary>Replaces the temporary buffer with positive item lines for the given pad SystemIds.</summary>
    procedure GetOrderedItems(PadIds: List of [Guid]; var TempItems: Record "NPR NPRE W.Pad.Line Out.Buffer" temporary; var CategoryByItem: Dictionary of [Code[20], Code[20]])
    var
        PadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
    begin
        PadMgt.GetOrderedItems(PadIds, TempItems, CategoryByItem);
    end;
}
