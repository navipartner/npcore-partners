codeunit 85675 "NPR NpCs Store Stock Test Subs"
{
    SingleInstance = true;

    var
        _StoreStockSubscriberCached: Boolean;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR System Event Wrapper", 'OnAfterGetDatabaseTableTriggerSetup', '', false, false)]
    local procedure EnableSalesLineTriggersOnAfterGetDatabaseTableTriggerSetup(TableId: Integer; var OnDatabaseInsert: Boolean; var OnDatabaseModify: Boolean; var OnDatabaseDelete: Boolean; var OnDatabaseRename: Boolean)
    begin
        if TableId <> Database::"Sales Line" then
            exit;
        OnDatabaseInsert := true;
        OnDatabaseModify := true;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Data Log Management", 'OnBeforeDatabaseInsert', '', false, false)]
    local procedure ReloadMonTablesOnBeforeDatabaseInsert(RecRef: RecordRef; var DataLogDisabled: Boolean; var MonitoredTablesLoaded: Boolean; var Handled: Boolean)
    begin
        ForceMonTablesReload(DataLogDisabled, MonitoredTablesLoaded);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Data Log Management", 'OnBeforeDatabaseModify', '', false, false)]
    local procedure ReloadMonTablesOnBeforeDatabaseModify(RecRef: RecordRef; var DataLogDisabled: Boolean; var MonitoredTablesLoaded: Boolean; var Handled: Boolean)
    begin
        ForceMonTablesReload(DataLogDisabled, MonitoredTablesLoaded);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Data Log Management", 'OnBeforeLoadMonTables', '', false, false)]
    local procedure ClearCachedSubscribersOnBeforeLoadMonTables(var TempDataLogSetup: Record "NPR Data Log Setup (Table)" temporary; var TempDataLogSubscriber: Record "NPR Data Log Subscriber" temporary; var Handled: Boolean)
    var
        SubscriberExists: Boolean;
    begin
        SubscriberExists := StoreStockSubscriberExists();
        if not (SubscriberExists or _StoreStockSubscriberCached) then
            exit;
        TempDataLogSubscriber.Reset();
        TempDataLogSubscriber.DeleteAll();
        _StoreStockSubscriberCached := SubscriberExists;
    end;

    local procedure ForceMonTablesReload(var DataLogDisabled: Boolean; var MonitoredTablesLoaded: Boolean)
    begin
        if StoreStockSubscriberExists() then begin
            DataLogDisabled := false;
            MonitoredTablesLoaded := false;
            exit;
        end;
        // One more reload after the test rolled the subscriber back, so the session cache drops it.
        if _StoreStockSubscriberCached then
            MonitoredTablesLoaded := false;
    end;

    local procedure StoreStockSubscriberExists(): Boolean
    var
        DataLogSubscriber: Record "NPR Data Log Subscriber";
    begin
        exit(DataLogSubscriber.Get(StoreStockSubscriberCode(), Database::"Sales Line", ''));
    end;

    procedure StoreStockSubscriberCode(): Code[30]
    begin
        exit('STORE_STOCK');
    end;
}
