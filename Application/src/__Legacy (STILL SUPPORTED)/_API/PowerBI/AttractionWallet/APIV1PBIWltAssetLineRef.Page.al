page 6151025 "NPR APIV1 PBI WltAssetLineRef"
{
    Extensible = false;
    Caption = 'PowerBI Wallet Asset Line References';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'walletAssetLineReference';
    EntitySetName = 'walletAssetLineReferences';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR WalletAssetLineReference";

    layout
    {
        area(Content)
        {
            repeater(AssetLineReferences)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(entryNo; Rec.EntryNo)
                {
                    Caption = 'Entry No.', Locked = true;
                }
                field(walletEntryNo; Rec.WalletEntryNo)
                {
                    Caption = 'Wallet Entry No.', Locked = true;
                }
                field(walletAssetLineEntryNo; Rec.WalletAssetLineEntryNo)
                {
                    Caption = 'Wallet Asset Line Entry No.', Locked = true;
                }
                field(expirationDate; Rec.ExpirationDate)
                {
                    Caption = 'Expiration Date', Locked = true;
                }
                field(supersededBy; Rec.SupersededBy)
                {
                    Caption = 'Superseded By', Locked = true;
                }
                field(assetType; Rec.AssetType)
                {
                    Caption = 'Asset Type', Locked = true;
                }
                field(assetReference; Rec.AssetReference)
                {
                    Caption = 'Asset Reference', Locked = true;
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
