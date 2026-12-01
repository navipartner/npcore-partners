#if not BC17
codeunit 6184652 "NPR Spfy Description Rollback"
{
    Access = Internal;

    trigger OnRun()
    var
        SpfyDescriptionFeature: Codeunit "NPR Spfy Description Feature";
    begin
        SpfyDescriptionFeature.SetFeatureEnabled(false);
    end;

    [CommitBehavior(CommitBehavior::Error)]
    internal procedure RollbackToMSDos()
    var
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        SpfyDescriptionLogSuppression: Codeunit "NPR Spfy Description Encoding";
        LogMessageStopwatch: Codeunit "NPR LogMessage Stopwatch";
        ConvertedCount: Integer;
        LossyCount: Integer;
    begin
        SpfyIntegrationSetup.LockTable();
        if not SpfyIntegrationSetup.Get() then
            exit;
        if not SpfyIntegrationSetup."Description Encoding UTF8" then
            exit;

        LogMessageStopwatch.LogStart(CompanyName(), 'NPR Spfy Description Rollback', 'RollbackToMSDos');
        BindSubscription(SpfyDescriptionLogSuppression);
        SpfyStoreItemLink.SetAutoCalcFields("Shopify Description");
        if SpfyStoreItemLink.FindSet(true) then
            repeat
                if SpfyStoreItemLink."Shopify Description".HasValue() then begin
                    if ConvertDescription(SpfyStoreItemLink) then
                        LossyCount += 1;
                    ConvertedCount += 1;
                end;
            until SpfyStoreItemLink.Next() = 0;

        SpfyIntegrationSetup."Description Encoding UTF8" := false;
        SpfyIntegrationSetup.Modify(false);
        UnbindSubscription(SpfyDescriptionLogSuppression);
        LogMessageStopwatch.LogFinish();
        Session.LogMessage('NPRSpfyDescriptionRollback', StrSubstNo('Shopify description rollback completed: %1 rows, %2 rows with unrepresentable characters.', ConvertedCount, LossyCount),
            Verbosity::Normal, DataClassification::SystemMetadata, TelemetryScope::ExtensionPublisher, 'Category', 'Shopify Upgrade');
    end;

    local procedure ConvertDescription(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link") Lossy: Boolean
    var
        SpfySyncStateMgt: Codeunit "NPR Spfy Sync State Mgt";
        Baseline: JsonObject;
        Input: InStream;
        Output: OutStream;
        FullText: BigText;
        Content: Text;
        StoredContent: Text;
        AdvanceBaseline: Boolean;
    begin
        SpfySyncStateMgt.GetBaseline(Database::"NPR Spfy Store-Item Link", SpfyStoreItemLink.SystemId, SpfyStoreItemLink."Shopify Store Code", Baseline);
        AdvanceBaseline := SpfySyncStateMgt.Facet(Baseline, SpfySyncStateMgt.GetStoreItemLinkHashKey()) = SpfySyncStateMgt.StoreItemLinkPayloadHash(SpfyStoreItemLink);

        SpfyStoreItemLink."Shopify Description".CreateInStream(Input, TextEncoding::UTF8);
        FullText.Read(Input);
        FullText.GetSubText(Content, 1);
        Clear(Input);
        Clear(SpfyStoreItemLink."Shopify Description");
        SpfyStoreItemLink."Shopify Description".CreateOutStream(Output, TextEncoding::MSDos);
        Output.WriteText(Content);
        Clear(Output);
        SpfyStoreItemLink.Modify(false);

        SpfyStoreItemLink.CalcFields("Shopify Description");
        SpfyStoreItemLink."Shopify Description".CreateInStream(Input, TextEncoding::MSDos);
        Clear(FullText);
        FullText.Read(Input);
        FullText.GetSubText(StoredContent, 1);
        Clear(Input);
        Lossy := StoredContent <> Content;

        if AdvanceBaseline then begin
            SpfyStoreItemLink.Get(SpfyStoreItemLink.Type, SpfyStoreItemLink."Item No.", SpfyStoreItemLink."Variant Code", SpfyStoreItemLink."Shopify Store Code");
            SpfySyncStateMgt.SetFacet(Baseline, SpfySyncStateMgt.GetStoreItemLinkHashKey(), SpfySyncStateMgt.StoreItemLinkPayloadHash(SpfyStoreItemLink));
            SpfySyncStateMgt.SaveBaseline(Database::"NPR Spfy Store-Item Link", SpfyStoreItemLink.SystemId, SpfyStoreItemLink."Shopify Store Code", Baseline);
        end;
    end;
}
#endif
