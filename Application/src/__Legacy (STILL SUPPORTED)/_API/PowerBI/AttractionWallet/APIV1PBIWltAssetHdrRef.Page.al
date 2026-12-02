page 6151009 "NPR APIV1 PBI WltAssetHdrRef"
{
    Extensible = false;
    Caption = 'PowerBI Wallet Asset Header References';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'walletAssetHeaderReference';
    EntitySetName = 'walletAssetHeaderReferences';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR WalletAssetHeaderReference";

    layout
    {
        area(Content)
        {
            repeater(AssetHeaderReferences)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(entryNo; Rec.EntryNo)
                {
                    Caption = 'Entry No.', Locked = true;
                }
                field(linkToTableId; Rec.LinkToTableId)
                {
                    Caption = 'Link To Table Id', Locked = true;
                }
                field(linkToSystemId; Rec.LinkToSystemId)
                {
                    Caption = 'Link To System Id', Locked = true;
                }
                field(linkToReference; Rec.LinkToReference)
                {
                    Caption = 'Link To Reference', Locked = true;
                }
                field(walletHeaderEntryNo; Rec.WalletHeaderEntryNo)
                {
                    Caption = 'Wallet Header Entry No.', Locked = true;
                }
                field(expirationDate; Rec.ExpirationDate)
                {
                    Caption = 'Expiration Date', Locked = true;
                }
                field(supersededBy; Rec.SupersededBy)
                {
                    Caption = 'Superseded By', Locked = true;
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
