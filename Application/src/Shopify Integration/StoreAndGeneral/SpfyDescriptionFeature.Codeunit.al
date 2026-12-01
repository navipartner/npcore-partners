#if not BC17
codeunit 6184842 "NPR Spfy Description Feature" implements "NPR Feature Management"
{
    Access = Internal;

    procedure AddFeature()
    var
        Feature: Record "NPR Feature";
        SpfyDescriptionEncoding: Codeunit "NPR Spfy Description Encoding";
        DescriptionLbl: Label 'Shopify descriptions in UTF-8. Enabling converts all descriptions to UTF-8; disabling converts them back to MSDos and may lose unsupported characters.', MaxLength = 2048;
    begin
        if Feature.Get(GetFeatureId()) then
            exit;
        Feature.Init();
        Feature.Id := GetFeatureId();
        Feature.Enabled := SpfyDescriptionEncoding.IsUTF8Storage();
        Feature.Description := DescriptionLbl;
        Feature.Validate(Feature, Enum::"NPR Feature"::"Shopify Description UTF8");
        Feature.Insert();
    end;

    procedure IsFeatureEnabled(): Boolean
    var
        Feature: Record "NPR Feature";
    begin
        if not Feature.Get(GetFeatureId()) then
            exit(false);
        exit(Feature.Enabled);
    end;

    procedure SetFeatureEnabled(NewEnabled: Boolean)
    var
        Feature: Record "NPR Feature";
    begin
        Feature.LockTable();
        Feature.Get(GetFeatureId());
        if Feature.Enabled = NewEnabled then
            exit;
        Feature.Validate(Enabled, NewEnabled);
        Feature.Modify(true);
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR Feature", 'OnBeforeValidateEvent', 'Enabled', false, false)]
    local procedure ConfirmEncodingChange(var Rec: Record "NPR Feature"; var xRec: Record "NPR Feature"; CurrFieldNo: Integer)
    var
        MigrateQst: Label 'Are you sure you want to migrate all Shopify descriptions in this company to UTF-8?\Pause Shopify imports, synchronization and description editing before continuing.';
        RollbackQst: Label 'Are you sure you want to convert all Shopify descriptions in this company back to MSDos? Characters that MSDos cannot represent will be lost.\Pause Shopify imports, synchronization and description editing before continuing.';
        Question: Text;
    begin
        if Rec.IsTemporary() or (Rec.Id <> GetFeatureId()) or (CurrFieldNo = 0) or (Rec.Enabled = xRec.Enabled) then
            exit;
        if Rec.Enabled then
            Question := MigrateQst
        else
            Question := RollbackQst;
        if not Confirm(Question, false) then
            Rec.Enabled := xRec.Enabled;
    end;

    [CommitBehavior(CommitBehavior::Error)]
    [EventSubscriber(ObjectType::Table, Database::"NPR Feature", 'OnBeforeModifyEvent', '', false, false)]
    local procedure ConvertDescriptionsBeforeFeatureChange(var Rec: Record "NPR Feature")
    var
        Feature: Record "NPR Feature";
        SpfyDescriptionEncoding: Codeunit "NPR Spfy Description Encoding";
        SpfyDescriptionRollback: Codeunit "NPR Spfy Description Rollback";
    begin
        if Rec.IsTemporary() or (Rec.Id <> GetFeatureId()) then
            exit;
        Feature.LockTable();
        Feature.Get(Rec.Id);
        if Feature.Enabled = Rec.Enabled then
            exit;
        if Rec.Enabled then
            SpfyDescriptionEncoding.MigrateToUTF8()
        else
            SpfyDescriptionRollback.RollbackToMSDos();
    end;

    local procedure GetFeatureId(): Text[50]
    begin
        exit('ShopifyDescriptionUTF8');
    end;
}
#endif
