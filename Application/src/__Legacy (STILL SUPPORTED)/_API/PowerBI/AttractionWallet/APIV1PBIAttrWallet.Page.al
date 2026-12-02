page 6150997 "NPR APIV1 PBI AttrWallet"
{
    Extensible = false;
    Caption = 'PowerBI Attraction Wallets';
    APIGroup = 'powerBI';
    APIPublisher = 'navipartner';
    APIVersion = 'v1.0';
    EntityName = 'attractionWallet';
    EntitySetName = 'attractionWallets';
    PageType = API;
    DataAccessIntent = ReadOnly;
    ODataKeyFields = SystemId;
    DelayedInsert = true;
    Editable = false;
    SourceTable = "NPR AttractionWallet";

    layout
    {
        area(Content)
        {
            repeater(Wallets)
            {
                field(id; Rec.SystemId)
                {
                    Caption = 'Id', Locked = true;
                }
                field(entryNo; Rec.EntryNo)
                {
                    Caption = 'Entry No.', Locked = true;
                }
                field(referenceNumber; Rec.ReferenceNumber)
                {
                    Caption = 'Reference Number', Locked = true;
                }
                field(originatesFromItemNo; Rec.OriginatesFromItemNo)
                {
                    Caption = 'Originates From Item No.', Locked = true;
                }
                field(description; Rec.Description)
                {
                    Caption = 'Description', Locked = true;
                }
                field(expirationDate; Rec.ExpirationDate)
                {
                    Caption = 'Expiration Date', Locked = true;
                }
                field(printCount; Rec.PrintCount)
                {
                    Caption = 'Print Count', Locked = true;
                }
                field(lastPrintAt; Rec.LastPrintAt)
                {
                    Caption = 'Last Print Date', Locked = true;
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
