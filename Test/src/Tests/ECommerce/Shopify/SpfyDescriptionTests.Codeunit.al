#if not BC17
codeunit 85676 "NPR Spfy Description Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _SpfyDescription: Codeunit "NPR Spfy Item Mgt. Public";
        _SpfyDescriptionEncoding: Codeunit "NPR Spfy Description Encoding";
        _SpfyDescriptionFeature: Codeunit "NPR Spfy Description Feature";
        _ExpectedEditorContent: Text;
        _ExpectedConfirmation: Text;
        _ConfirmEncodingChange: Boolean;

    [Test]
    [HandlerFunctions('CheckDescriptionEditorAndCancel')]
    procedure LegacyDescriptionEditorPreservesContent()
    begin
        // [GIVEN] Descriptions are stored in the legacy encoding and the feature flag is off.
        Initialize(false);
        // [WHEN] A legacy description is opened in the editor and cancelled. [THEN] the editor shows what the legacy reader returned and the stored description is unchanged.
        AssertLegacyDescriptionEditor();
    end;

    [Test]
    [HandlerFunctions('CheckDescriptionEditorAndCancel')]
    procedure UTF8DescriptionEditorPreservesContent()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        // [GIVEN] Descriptions are already migrated to UTF-8, the feature flag is on, and a link holds a Unicode description.
        Initialize(true);
        _ExpectedEditorContent := 'En mørk familiehistorie. ‘Alt andet er gift’ æøå 中文 😀';
        CreateLink(SpfyStoreItemLink, _ExpectedEditorContent, TextEncoding::UTF8);
        // [WHEN] The description editor is opened and cancelled.
        OpenDescriptionEditorAndCancel(SpfyStoreItemLink);
        // [THEN] The editor received the Unicode description (asserted in the handler) and the stored bytes are unchanged.
        _Assert.AreEqual(_ExpectedEditorContent, ReadRaw(SpfyStoreItemLink, TextEncoding::UTF8), 'Cancel must preserve migrated description bytes');
    end;

    [Test]
    procedure LegacyDescriptionSetterKeepsDefaultEncoding()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        TypeHelper: Codeunit "Type Helper";
        Input: InStream;
    begin
        // [GIVEN] Descriptions are stored in the legacy encoding, the feature flag is off, and a link has no description.
        Initialize(false);
        CreateLink(SpfyStoreItemLink, '', TextEncoding::MSDos);
        // [WHEN] A description with Danish characters is written through the public setter.
        _SpfyDescription.SetShopifyDescription(SpfyStoreItemLink, 'En mørk familiehistorie. Kompromisløs. Først på tværs.');
        SpfyStoreItemLink.Modify(false);
        // [THEN] A legacy reader that specifies no encoding still decodes it, and the migration is not activated.
        SpfyStoreItemLink.Get(SpfyStoreItemLink.Type, SpfyStoreItemLink."Item No.", SpfyStoreItemLink."Variant Code", SpfyStoreItemLink."Shopify Store Code");
        SpfyStoreItemLink.CalcFields("Shopify Description");
        SpfyStoreItemLink."Shopify Description".CreateInStream(Input);
        _Assert.AreEqual('En mørk familiehistorie. Kompromisløs. Først på tværs.',
            TypeHelper.ReadAsTextWithSeparator(Input, TypeHelper.CRLFSeparator()), 'Legacy readers must still decode new descriptions');
        _Assert.IsFalse(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Writing must not activate migration');
    end;

    [Test]
    procedure DescriptionClearRemovesBlob()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        // [GIVEN] Descriptions are migrated to UTF-8 and a link holds a description.
        Initialize(true);
        CreateLink(SpfyStoreItemLink, 'old description', TextEncoding::UTF8);
        // [WHEN] The description is set to an empty text.
        _SpfyDescription.SetShopifyDescription(SpfyStoreItemLink, '');
        SpfyStoreItemLink.Modify(false);
        SpfyStoreItemLink.Get(SpfyStoreItemLink.Type, SpfyStoreItemLink."Item No.", SpfyStoreItemLink."Variant Code", SpfyStoreItemLink."Shopify Store Code");
        // [THEN] The BLOB is removed and the getter returns an empty text.
        SpfyStoreItemLink.CalcFields("Shopify Description");
        _Assert.IsFalse(SpfyStoreItemLink."Shopify Description".HasValue(), 'Clearing must remove the BLOB');
        _Assert.AreEqual('', _SpfyDescription.GetShopifyDescription(SpfyStoreItemLink), 'Empty descriptions must read as empty');
    end;

    [Test]
    procedure DescriptionRoundTripsLongUnicodeHtml()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        Content: Text;
    begin
        // [GIVEN] Descriptions are migrated to UTF-8, a link has no description, and the new content is over 110,000 multi-byte characters long.
        Initialize(true);
        Content := '<p title="quotes">æøå ÆØÅ é ü čćžšđ Кириллица 中文 😀 &amp;' + PadStr('', 110000, '中') + '😀</p>';
        CreateLink(SpfyStoreItemLink, '', TextEncoding::UTF8);
        // [WHEN] The long content is written through the public setter.
        _SpfyDescription.SetShopifyDescription(SpfyStoreItemLink, Content);
        SpfyStoreItemLink.Modify(false);
        // [THEN] Neither the stored bytes nor the getter truncate it.
        _Assert.AreEqual(Content, ReadRaw(SpfyStoreItemLink, TextEncoding::UTF8), 'Long writes must not truncate');
        _Assert.AreEqual(Content, _SpfyDescription.GetShopifyDescription(SpfyStoreItemLink), 'Long reads must not truncate');
    end;

    [Test]
    [HandlerFunctions('ConfirmEncodingChange')]
    procedure MigrationPreservesAllLinesAndDisabledVariants()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        SpfyStoreItemVariantLink: Record "NPR Spfy Store-Item Link";
        TypeHelper: Codeunit "Type Helper";
        Content: Text;
    begin
        // [GIVEN] The feature flag is off, an item link holds a long legacy description with mixed LF and CRLF line breaks, and a variant link on another store holds a legacy description.
        Initialize(false);
        Content := '<p>æøå é ü</p>' + TypeHelper.LFSeparator() + TypeHelper.CRLFSeparator() +
            PadStr('', 110000, 'x') + TypeHelper.CRLFSeparator() + TypeHelper.LFSeparator();
        CreateLink(SpfyStoreItemLink, Content, TextEncoding::MSDos);
        CreateLink(SpfyStoreItemVariantLink, 'variant æøå', TextEncoding::MSDos);
        SpfyStoreItemVariantLink.Delete(false);
        SpfyStoreItemVariantLink.Type := SpfyStoreItemVariantLink.Type::Variant;
        SpfyStoreItemVariantLink."Variant Code" := 'V1';
        SpfyStoreItemVariantLink."Shopify Store Code" := 'OTHER';
        SpfyStoreItemVariantLink.Insert(false);
        // [WHEN] The migration runs.
        _ExpectedConfirmation := 'Are you sure you want to migrate all Shopify descriptions in this company to UTF-8?';
        _ConfirmEncodingChange := true;
        ChangeFeatureOnPage(true);
        // [THEN] Both descriptions read back unchanged as UTF-8 and the completion is persisted.
        _Assert.AreEqual(Content, ReadRaw(SpfyStoreItemLink, TextEncoding::UTF8), 'Migration must preserve exact newlines and long text');
        _Assert.AreEqual('variant æøå', ReadRaw(SpfyStoreItemVariantLink, TextEncoding::UTF8), 'Disabled variant/store rows must also migrate');
        _Assert.IsTrue(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Completion must be persisted');
        _Assert.IsTrue(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Confirmed migration must enable the feature');
    end;

    [Test]
    procedure DisablingConvertsBackToMSDos()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        Initialize(true);
        CreateLink(SpfyStoreItemLink, 'æøå é ü', TextEncoding::UTF8);
        _SpfyDescriptionFeature.SetFeatureEnabled(false);
        _Assert.IsFalse(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Disabling must switch storage to MSDos');
        _Assert.IsFalse(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Disabling must persist the feature setting');
        _Assert.AreEqual('æøå é ü', ReadRaw(SpfyStoreItemLink, TextEncoding::MSDos), 'Disabling must convert stored descriptions');
        _Assert.AreEqual('æøå é ü', _SpfyDescription.GetShopifyDescription(SpfyStoreItemLink), 'Readers must use the disabled feature state');
        _SpfyDescriptionFeature.SetFeatureEnabled(true);
        _Assert.IsTrue(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Re-enabling must switch storage to UTF8');
        _Assert.IsTrue(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Re-enabling must persist the feature setting');
        _Assert.AreEqual('æøå é ü', ReadRaw(SpfyStoreItemLink, TextEncoding::UTF8), 'Re-enabling must convert descriptions back to UTF8');
    end;

    [Test]
    procedure EmptyCompanyEnableCreatesEncodingSetup()
    var
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        // [GIVEN] The feature flag is off and the company has no store-item links.
        Initialize(false);
        SpfyStoreItemLink.DeleteAll(false);
        SpfyIntegrationSetup.DeleteAll(false);
        // [WHEN] The migration runs.
        _SpfyDescriptionFeature.SetFeatureEnabled(true);
        // [THEN] UTF-8 storage is marked as complete.
        _Assert.IsTrue(SpfyIntegrationSetup.Get(), 'Enabling must create setup to persist the storage encoding');
        _Assert.IsTrue(SpfyIntegrationSetup."Description Encoding UTF8", 'An empty company must adopt UTF8');
        _Assert.IsTrue(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Enabling must persist the feature setting');
    end;

    [Test]
    [HandlerFunctions('ConfirmEncodingChange')]
    procedure FeaturePageCancelEnablePreservesLegacy()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        VersionBefore: BigInteger;
    begin
        Initialize(false);
        CreateLink(SpfyStoreItemLink, 'æøå', TextEncoding::MSDos);
        VersionBefore := SpfyStoreItemLink.SystemRowVersion;
        _ExpectedConfirmation := 'Are you sure you want to migrate all Shopify descriptions in this company to UTF-8?';
        _ConfirmEncodingChange := false;
        ChangeFeatureOnPage(true);
        _Assert.IsFalse(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Cancelled enable must retain MSDos storage');
        _Assert.IsFalse(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Cancelled enable must leave the feature setting disabled');
        _Assert.AreEqual('æøå', ReadRaw(SpfyStoreItemLink, TextEncoding::MSDos), 'Cancelled enable must preserve legacy descriptions');
        _Assert.AreEqual(VersionBefore, SpfyStoreItemLink.SystemRowVersion, 'Cancelled enable must not rewrite descriptions');
    end;

    [Test]
    [HandlerFunctions('ConfirmEncodingChange')]
    procedure FeaturePageDisableWarnsAndConverts()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        Initialize(true);
        CreateLink(SpfyStoreItemLink, 'æøå 中文 😀', TextEncoding::UTF8);
        _ExpectedConfirmation := 'Characters that MSDos cannot represent will be lost.';
        _ConfirmEncodingChange := true;
        ChangeFeatureOnPage(false);
        _Assert.IsFalse(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Confirmed disable must persist MSDos storage');
        _Assert.IsFalse(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Confirmed disable must also persist the feature setting');
        _Assert.AreEqual(ReadRaw(SpfyStoreItemLink, TextEncoding::MSDos), _SpfyDescription.GetShopifyDescription(SpfyStoreItemLink), 'Reader must match the converted MSDos content');
        _Assert.IsTrue(_SpfyDescription.GetShopifyDescription(SpfyStoreItemLink).Contains('æøå'), 'Representable characters must survive rollback');
        _Assert.IsFalse(_SpfyDescription.GetShopifyDescription(SpfyStoreItemLink).Contains('中文'), 'MSDos cannot retain Chinese characters');
    end;

    [Test]
    [HandlerFunctions('ConfirmEncodingChange')]
    procedure FeaturePageCancelDisablePreservesUnicode()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        VersionBefore: BigInteger;
    begin
        Initialize(true);
        CreateLink(SpfyStoreItemLink, 'æøå 中文 😀', TextEncoding::UTF8);
        VersionBefore := SpfyStoreItemLink.SystemRowVersion;
        _ExpectedConfirmation := 'Characters that MSDos cannot represent will be lost.';
        _ConfirmEncodingChange := false;
        ChangeFeatureOnPage(false);
        _Assert.IsTrue(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Cancelled disable must retain UTF8 storage');
        _Assert.IsTrue(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Cancelled disable must leave the feature setting enabled');
        _Assert.AreEqual('æøå 中文 😀', ReadRaw(SpfyStoreItemLink, TextEncoding::UTF8), 'Cancelled disable must preserve Unicode');
        _Assert.AreEqual(VersionBefore, SpfyStoreItemLink.SystemRowVersion, 'Cancelled disable must not rewrite descriptions');
    end;

    [Test]
    procedure FeatureRegistrationPreservesMigratedDescriptions()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        FeatureManagementInstall: Codeunit "NPR Feature Management Install";
        VersionBefore: BigInteger;
    begin
        Initialize(true);
        CreateLink(SpfyStoreItemLink, '中文 😀 čćžšđ', TextEncoding::UTF8);
        VersionBefore := SpfyStoreItemLink.SystemRowVersion;
        FeatureManagementInstall.AddFeatures();
        _Assert.IsTrue(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Feature registration must preserve enabled storage');
        _Assert.IsTrue(_SpfyDescriptionFeature.IsFeatureEnabled(), 'Feature registration must preserve the feature setting');
        _Assert.AreEqual('中文 😀 čćžšđ', ReadRaw(SpfyStoreItemLink, TextEncoding::UTF8), 'Registration must not convert UTF8 a second time');
        _Assert.AreEqual(VersionBefore, SpfyStoreItemLink.SystemRowVersion, 'Registration must not rewrite descriptions');
    end;

    local procedure AssertLegacyDescriptionEditor()
    var
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
        TypeHelper: Codeunit "Type Helper";
        Input: InStream;
        Output: OutStream;
        RawContentBefore: Text;
    begin
        CreateLink(SpfyStoreItemLink, '', TextEncoding::MSDos);
        // Reproduce the original writer without specifying an encoding.
        SpfyStoreItemLink."Shopify Description".CreateOutStream(Output);
        Output.WriteText('En mørk familiehistorie. Kompromisløs og krybende.' + TypeHelper.CRLFSeparator() +
            'Først på tværs. ‘Alt andet er gift’');
        Clear(Output);
        SpfyStoreItemLink.Modify(false);
        SpfyStoreItemLink.Get(SpfyStoreItemLink.Type, SpfyStoreItemLink."Item No.", SpfyStoreItemLink."Variant Code", SpfyStoreItemLink."Shopify Store Code");
        RawContentBefore := ReadRaw(SpfyStoreItemLink, TextEncoding::MSDos);
        SpfyStoreItemLink.CalcFields("Shopify Description");
        SpfyStoreItemLink."Shopify Description".CreateInStream(Input);
        // The legacy codepage may substitute curly quotes; preserve exactly what the old reader returned.
        _ExpectedEditorContent := TypeHelper.ReadAsTextWithSeparator(Input, TypeHelper.CRLFSeparator());
        _Assert.IsTrue(_ExpectedEditorContent.Contains('mørk'), 'Fixture must retain Danish characters');
        _Assert.AreEqual(_ExpectedEditorContent, _SpfyDescription.GetShopifyDescription(SpfyStoreItemLink), 'Getter must agree with the original reader');
        OpenDescriptionEditorAndCancel(SpfyStoreItemLink);
        // The page client may save the row on close, which bumps SystemRowVersion; the description bytes are what must not change.
        _Assert.AreEqual(RawContentBefore, ReadRaw(SpfyStoreItemLink, TextEncoding::MSDos), 'Opening and cancelling must not rewrite the description');
        _Assert.IsFalse(_SpfyDescriptionEncoding.IsUTF8Storage(), 'Opening must not activate migration');
    end;

    local procedure OpenDescriptionEditorAndCancel(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link")
    var
        SpfyStoreItemLinks: TestPage "NPR Spfy Store-Item Links Subp";
    begin
        SpfyStoreItemLinks.OpenEdit();
        SpfyStoreItemLinks.GoToRecord(SpfyStoreItemLink);
        SpfyStoreItemLinks."Shopify Description".AssistEdit();
        SpfyStoreItemLinks.Close();
    end;

    [ModalPageHandler]
    procedure CheckDescriptionEditorAndCancel(var TextEditorDialog: Page "NPR Text Editor Dialog"; var Response: Action)
    begin
        _Assert.AreEqual(_ExpectedEditorContent, TextEditorDialog.GetContent(), 'Editor must receive the description in the correct encoding');
        Response := Action::Cancel;
    end;

    local procedure ChangeFeatureOnPage(Enabled: Boolean)
    var
        Feature: Record "NPR Feature";
        FeatureManagement: TestPage "NPR Feature Management";
    begin
        Feature.Get('ShopifyDescriptionUTF8');
        FeatureManagement.OpenEdit();
        FeatureManagement.GoToRecord(Feature);
        FeatureManagement.Enabled.SetValue(Enabled);
        FeatureManagement.Close();
    end;

    [ConfirmHandler]
    procedure ConfirmEncodingChange(Question: Text[1024]; var Reply: Boolean)
    begin
        _Assert.IsTrue(Question.Contains(_ExpectedConfirmation), 'Confirmation must explain the encoding change');
        Reply := _ConfirmEncodingChange;
    end;

    local procedure Initialize(Migrated: Boolean)
    var
        Feature: Record "NPR Feature";
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        SpfyStoreItemLink.SetFilter("Shopify Store Code", '%1|%2', 'ENCODING-TEST', 'OTHER');
        SpfyStoreItemLink.DeleteAll(false);
        if not SpfyIntegrationSetup.Get() then
            SpfyIntegrationSetup.Insert(false);
        SpfyIntegrationSetup."Description Encoding UTF8" := Migrated;
        SpfyIntegrationSetup.Modify(false);
        Feature.SetRange(Feature, Feature.Feature::"Shopify Description UTF8");
        Feature.DeleteAll(false);
        Feature.Init();
        Feature.Id := 'ShopifyDescriptionUTF8';
        Feature.Feature := Feature.Feature::"Shopify Description UTF8";
        Feature.Enabled := Migrated;
        Feature.Insert(false);
    end;

    local procedure CreateLink(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link"; Content: Text; Encoding: TextEncoding)
    var
        Output: OutStream;
    begin
        Clear(SpfyStoreItemLink);
        SpfyStoreItemLink."Item No." := CopyStr(DelChr(Format(CreateGuid()), '=', '{}-'), 1, 20);
        SpfyStoreItemLink."Shopify Store Code" := 'ENCODING-TEST';
        if Content <> '' then begin
            SpfyStoreItemLink."Shopify Description".CreateOutStream(Output, Encoding);
            Output.WriteText(Content);
        end;
        SpfyStoreItemLink.Insert(false);
    end;

    local procedure ReadRaw(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link"; Encoding: TextEncoding) Content: Text
    var
        Input: InStream;
        FullText: BigText;
    begin
        SpfyStoreItemLink.Get(SpfyStoreItemLink.Type, SpfyStoreItemLink."Item No.", SpfyStoreItemLink."Variant Code", SpfyStoreItemLink."Shopify Store Code");
        SpfyStoreItemLink.CalcFields("Shopify Description");
        SpfyStoreItemLink."Shopify Description".CreateInStream(Input, Encoding);
        FullText.Read(Input);
        FullText.GetSubText(Content, 1);
    end;
}
#endif
