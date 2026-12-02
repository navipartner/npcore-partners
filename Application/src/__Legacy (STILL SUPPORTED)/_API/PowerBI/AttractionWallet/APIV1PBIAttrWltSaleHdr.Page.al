page 6150999 "NPR APIV1 PBI AttrWltSaleHdr"
{
    Extensible = false;
    Caption = 'PowerBI Attraction Wallet Sale Headers';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'attractionWalletSaleHeader';
    EntitySetName = 'attractionWalletSaleHeaders';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR AttractionWalletSaleHdr";

    layout
    {
        area(Content)
        {
            repeater(SaleHeaders)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(saleHeaderSystemId; Rec.SaleHeaderSystemId)
                {
                    Caption = 'Sale Header System Id', Locked = true;
                }
                field(walletNumber; Rec.WalletNumber)
                {
                    Caption = 'Wallet Number', Locked = true;
                }
                field(name; Rec.Name)
                {
                    Caption = 'Name', Locked = true;
                }
                field(referenceNumber; Rec.ReferenceNumber)
                {
                    Caption = 'Wallet Reference Number', Locked = true;
                }
                field(walletEntryNo; Rec.WalletEntryNo)
                {
                    Caption = 'Wallet Entry No', Locked = true;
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
