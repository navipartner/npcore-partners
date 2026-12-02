page 6151031 "NPR APIV1 PBI WltAssetSetup"
{
    Extensible = false;
    Caption = 'PowerBI Wallet Asset Setups';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'walletAssetSetup';
    EntitySetName = 'walletAssetSetups';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR WalletAssetSetup";

    layout
    {
        area(Content)
        {
            repeater(AssetSetups)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field("code"; Rec."Code")
                {
                    Caption = 'Code', Locked = true;
                }
                field(enabled; Rec.Enabled)
                {
                    Caption = 'Enabled', Locked = true;
                }
                field(referencePattern; Rec.ReferencePattern)
                {
                    Caption = 'Wallet Reference Pattern', Locked = true;
                }
                field(extReferencePattern; Rec.ExtReferencePattern)
                {
                    Caption = 'Wallet External Reference Pattern', Locked = true;
                }
                field(enableEndOfSalePrint; Rec.EnableEndOfSalePrint)
                {
                    Caption = 'Enable End Of Sale Print', Locked = true;
                }
                field(updateAssetPrintedInformation; Rec.UpdateAssetPrintedInformation)
                {
                    Caption = 'Increment Asset Print Information', Locked = true;
                }
                field(npDesignerTemplateId; Rec.NPDesignerTemplateId)
                {
                    Caption = 'Design Layout Id', Locked = true;
                }
                field(npDesignerTemplateLabel; Rec.NPDesignerTemplateLabel)
                {
                    Caption = 'Design Layout Label', Locked = true;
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
