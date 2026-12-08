#if not BC17
codeunit 6184828 "NPR Spfy Assigned ID Mgt."
{
    Access = Public;

    var
        _SpfyAssignedIDMgtImpl: Codeunit "NPR Spfy Assigned ID Mgt Impl.";

    /// <summary>
    /// A return document carried its Shopify return id as Entry ID until it got its own Return ID type, so asked for the Entry ID of one that has none, this returns its Return ID.
    /// </summary>
    procedure GetAssignedShopifyID(BCRecID: RecordId; ShopifyIDType: Enum "NPR Spfy ID Type"): Text[30]
    var
        ShopifyID: Text[30];
    begin
        ShopifyID := _SpfyAssignedIDMgtImpl.GetAssignedShopifyID(BCRecID, ShopifyIDType);
        if ShopifyID = '' then
            if (ShopifyIDType = ShopifyIDType::"Entry ID") and IsReturnDocumentTable(BCRecID.TableNo()) then
                ShopifyID := _SpfyAssignedIDMgtImpl.GetAssignedShopifyID(BCRecID, ShopifyIDType::"Return ID");
        exit(ShopifyID);
    end;

    procedure AssignShopifyID(BCRecID: RecordId; ShopifyIDType: Enum "NPR Spfy ID Type"; NewShopifyID: Text[30]; WithCheck: Boolean)
    begin
        _SpfyAssignedIDMgtImpl.AssignShopifyID(BCRecID, ShopifyIDType, NewShopifyID, WithCheck);
    end;

    procedure RemoveAssignedShopifyID(BCRecID: RecordId; ShopifyIDType: Enum "NPR Spfy ID Type")
    begin
        _SpfyAssignedIDMgtImpl.RemoveAssignedShopifyID(BCRecID, ShopifyIDType);
    end;

    procedure CopyAssignedShopifyID(FromBCRecID: RecordId; ToBCRecID: RecordId; ShopifyIDType: Enum "NPR Spfy ID Type")
    begin
        _SpfyAssignedIDMgtImpl.CopyAssignedShopifyID(FromBCRecID, ToBCRecID, ShopifyIDType);
    end;

    /// <summary>
    /// A lookup by Entry ID also finds return documents stamped with the id as their Return ID, as it did before returns got their own type.
    /// </summary>
    procedure FilterWhereUsed(ShopifyIDType: Enum "NPR Spfy ID Type"; ShopifyID: Text[30]; ForUpdate: Boolean; var ShopifyAssignedID: Record "NPR Spfy Assigned ID")
    begin
        _SpfyAssignedIDMgtImpl.FilterWhereUsed(ShopifyIDType, ShopifyID, ForUpdate, ShopifyAssignedID);
        if ShopifyIDType = ShopifyIDType::"Entry ID" then
            ShopifyAssignedID.SetFilter("Shopify ID Type", '%1|%2', ShopifyIDType::"Entry ID", ShopifyIDType::"Return ID");
    end;

    /// <summary>
    /// A lookup by Entry ID in a return document table also finds the documents stamped with the id as their Return ID, as it did before returns got their own type.
    /// </summary>
    procedure FilterWhereUsedInTable(TableNo: Integer; ShopifyIDType: Enum "NPR Spfy ID Type"; ShopifyID: Text[30]; var ShopifyAssignedID: Record "NPR Spfy Assigned ID")
    begin
        _SpfyAssignedIDMgtImpl.FilterWhereUsedInTable(TableNo, ShopifyIDType, ShopifyID, ShopifyAssignedID);
        if (ShopifyIDType = ShopifyIDType::"Entry ID") and IsReturnDocumentTable(TableNo) then
            ShopifyAssignedID.SetFilter("Shopify ID Type", '%1|%2', ShopifyIDType::"Entry ID", ShopifyIDType::"Return ID");
    end;

    local procedure IsReturnDocumentTable(TableNo: Integer): Boolean
    begin
        exit(TableNo in [Database::"Sales Header", Database::"Return Receipt Header", Database::"Sales Cr.Memo Header"]);
    end;
}
#endif