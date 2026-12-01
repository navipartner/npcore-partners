#if not BC17
codeunit 6184610 "NPR Spfy Description Encoding"
{
    Access = Internal;
    EventSubscriberInstance = Manual;

    internal procedure IsUTF8Storage(): Boolean
    var
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
    begin
        if not SpfyIntegrationSetup.Get() then
            exit(false);
        exit(SpfyIntegrationSetup."Description Encoding UTF8");
    end;

    [CommitBehavior(CommitBehavior::Error)]
    internal procedure MigrateToUTF8()
    var
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        SpfyDescriptionLogSuppression: Codeunit "NPR Spfy Description Encoding";
        LogMessageStopwatch: Codeunit "NPR LogMessage Stopwatch";
        ConvertedCount: Integer;
    begin
        if IsUTF8Storage() then
            exit;

        // Serialize migrations, including initial setup creation. Writers must be paused for activation.
        SpfyIntegrationSetup.LockTable();
        SpfyIntegrationSetup.GetRecordOnce(true);
        if SpfyIntegrationSetup."Description Encoding UTF8" then
            exit;

        LogMessageStopwatch.LogStart(CompanyName(), 'NPR Spfy Description Encoding', 'MigrateToUTF8');
        // Binding is scoped to this local instance and unwinds on error. Never change the
        // SingleInstance Data Log disabled flag: it survives a failed interactive action.
        BindSubscription(SpfyDescriptionLogSuppression);
        SpfyStoreItemLink.SetAutoCalcFields("Shopify Description");
        if SpfyStoreItemLink.FindSet(true) then
            repeat
                if SpfyStoreItemLink."Shopify Description".HasValue() then begin
                    ConvertDescription(SpfyStoreItemLink);
                    ConvertedCount += 1;
                end;
            until SpfyStoreItemLink.Next() = 0;

        SpfyIntegrationSetup."Description Encoding UTF8" := true;
        SpfyIntegrationSetup.Modify(false);
        UnbindSubscription(SpfyDescriptionLogSuppression);
        LogMessageStopwatch.LogFinish();
        Session.LogMessage('NPRSpfyDescriptionUTF8', StrSubstNo('Shopify description conversion completed: %1 rows.', ConvertedCount),
            Verbosity::Normal, DataClassification::SystemMetadata, TelemetryScope::ExtensionPublisher, 'Category', 'Shopify Upgrade');
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Data Log Management", 'OnBeforeDatabaseModify', '', false, false)]
    local procedure SuppressDescriptionDataLog(RecRef: RecordRef; var DataLogDisabled: Boolean; var MonitoredTablesLoaded: Boolean; var Handled: Boolean)
    begin
        if RecRef.Number() = Database::"NPR Spfy Store-Item Link" then
            Handled := true;
    end;

    local procedure ConvertDescription(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link")
    var
        SpfySyncStateMgt: Codeunit "NPR Spfy Sync State Mgt";
        Baseline: JsonObject;
        Input: InStream;
        Output: OutStream;
        FullText: BigText;
        Content: Text;
        AdvanceBaseline: Boolean;
    begin
        SpfySyncStateMgt.GetBaseline(Database::"NPR Spfy Store-Item Link", SpfyStoreItemLink.SystemId, SpfyStoreItemLink."Shopify Store Code", Baseline);
        AdvanceBaseline := SpfySyncStateMgt.Facet(Baseline, SpfySyncStateMgt.GetStoreItemLinkHashKey()) = SpfySyncStateMgt.StoreItemLinkPayloadHash(SpfyStoreItemLink);

        SpfyStoreItemLink."Shopify Description".CreateInStream(Input, TextEncoding::MSDos);
        FullText.Read(Input);
        FullText.GetSubText(Content, 1);
        Clear(Input);
        Clear(SpfyStoreItemLink."Shopify Description");
        SpfyStoreItemLink."Shopify Description".CreateOutStream(Output, TextEncoding::UTF8);
        Output.WriteText(Content);
        Clear(Output);
        SpfyStoreItemLink.Modify(false);

        // Only an encoding-only change may advance the baseline; preserve unsent edits and all other facets.
        if AdvanceBaseline then begin
            SpfyStoreItemLink.Get(SpfyStoreItemLink.Type, SpfyStoreItemLink."Item No.", SpfyStoreItemLink."Variant Code", SpfyStoreItemLink."Shopify Store Code");
            SpfySyncStateMgt.SetFacet(Baseline, SpfySyncStateMgt.GetStoreItemLinkHashKey(), SpfySyncStateMgt.StoreItemLinkPayloadHash(SpfyStoreItemLink));
            SpfySyncStateMgt.SaveBaseline(Database::"NPR Spfy Store-Item Link", SpfyStoreItemLink.SystemId, SpfyStoreItemLink."Shopify Store Code", Baseline);
        end;
    end;
}
#endif
