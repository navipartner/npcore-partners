/// <summary>
/// Whether a Shopify refund document is a return or a refund without one. Used by both import paths; it keeps its released name because it types stored fields and AppSource refuses a field type rename.
/// </summary>
enum 6014670 "NPR Spfy Legacy Return Source"
{
    Access = Internal;
    Extensible = false;
    Caption = 'Shopify Legacy Return Source';

    value(0; Return) { Caption = 'Return'; }
    value(1; Refund) { Caption = 'Refund'; }
}
