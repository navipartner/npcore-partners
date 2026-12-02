page 6151010 "NPR APIV1 PBI WltAssetLine"
{
    Extensible = false;
    Caption = 'PowerBI Wallet Asset Lines';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'walletAssetLine';
    EntitySetName = 'walletAssetLines';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR WalletAssetLine";

    layout
    {
        area(Content)
        {
            repeater(AssetLines)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(entryNo; Rec.EntryNo)
                {
                    Caption = 'Entry No.', Locked = true;
                }
                field(transactionId; Rec.TransactionId)
                {
                    Caption = 'Transaction Id', Locked = true;
                }
                field(itemNo; Rec.ItemNo)
                {
                    Caption = 'Item No.', Locked = true;
                }
                field(description; Rec.Description)
                {
                    Caption = 'Description', Locked = true;
                }
                field(type; Rec.Type)
                {
                    Caption = 'Type', Locked = true;
                }
                field(lineTypeSystemId; Rec.LineTypeSystemId)
                {
                    Caption = 'Line Type System Id', Locked = true;
                }
                field(lineTypeReference; Rec.LineTypeReference)
                {
                    Caption = 'Line Type Reference', Locked = true;
                }
                field(documentNumber; Rec.DocumentNumber)
                {
                    Caption = 'Document Number', Locked = true;
                }
                field(transferControlledBy; Rec.TransferControlledBy)
                {
                    Caption = 'Transfer Controlled By', Locked = true;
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
