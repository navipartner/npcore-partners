page 6150998 "NPR APIV1 PBI AttrWltExtRef"
{
    Extensible = false;
    Caption = 'PowerBI Attraction Wallet External References';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'attractionWalletExtRef';
    EntitySetName = 'attractionWalletExtRefs';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR AttractionWalletExtRef";

    layout
    {
        area(Content)
        {
            repeater(ExternalReferences)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(externalReference; Rec.ExternalReference)
                {
                    Caption = 'External Reference', Locked = true;
                }
                field(walletEntryNo; Rec.WalletEntryNo)
                {
                    Caption = 'Wallet Id', Locked = true;
                }
                field(blockedAt; Rec.BlockedAt)
                {
                    Caption = 'Blocked At', Locked = true;
                }
                field(expiresAt; Rec.ExpiresAt)
                {
                    Caption = 'Expires At', Locked = true;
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
