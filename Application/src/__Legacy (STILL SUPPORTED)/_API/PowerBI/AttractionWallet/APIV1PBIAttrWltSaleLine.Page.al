page 6151001 "NPR APIV1 PBI AttrWltSaleLine"
{
    Extensible = false;
    Caption = 'PowerBI Attraction Wallet Sale Lines';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'attractionWalletSaleLine';
    EntitySetName = 'attractionWalletSaleLines';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR AttractionWalletSaleLine";

    layout
    {
        area(Content)
        {
            repeater(SaleLines)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(saleHeaderSystemId; Rec.SaleHeaderSystemId)
                {
                    Caption = 'Sale Header System Id', Locked = true;
                }
                field(lineNumber; Rec.LineNumber)
                {
                    Caption = 'Line Number', Locked = true;
                }
                field(walletNumber; Rec.WalletNumber)
                {
                    Caption = 'Wallet Number', Locked = true;
                }
                field(saleLineId; Rec.SaleLineId)
                {
                    Caption = 'Sales Line Id', Locked = true;
                }
                field(actionType; Rec.ActionType)
                {
                    Caption = 'Action Type', Locked = true;
                }
                field(assetTableId; Rec.AssetTableId)
                {
                    Caption = 'Asset Table Id', Locked = true;
                }
                field(assetSystemId; Rec.AssetSystemId)
                {
                    Caption = 'Asset System Id', Locked = true;
                }
                field(systemCreatedAt; Rec.SystemCreatedAt)
                {
                    Caption = 'System Created At', Locked = true;
                }
                field(systemCreatedBy; Rec.SystemCreatedBy)
                {
                    Caption = 'System Created By', Locked = true;
                }
                field(systemModifiedAt; Rec.SystemModifiedAt)
                {
                    Caption = 'System Modified At', Locked = true;
                }
                field(systemModifiedBy; Rec.SystemModifiedBy)
                {
                    Caption = 'System Modified By', Locked = true;
                }
                field(systemRowVersion; Rec.SystemRowVersion)
                {
                    Caption = 'System Row Version', Locked = true;
                }
            }
        }
    }
}
