codeunit 6151170 "NPR Spfy Legacy Return Import"
{
    Access = Internal;
    TableNo = "NPR Spfy NC Return Queue";

    trigger OnRun()
    begin
        ImportReturn(Rec);
    end;

    var
        _RefundImport: Codeunit "NPR Spfy Refund Import";

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _RefundImport.SetGraphQLClient(GraphQLClient);
    end;

    /// <summary>
    /// Runs the shared refund import for the queue row and records its outcome on the row; the draft is committed with the row before it is posted.
    /// </summary>
    local procedure ImportReturn(var QueueRow: Record "NPR Spfy NC Return Queue")
    var
        ShopifyStore: Record "NPR Spfy Store";
        SalesHeader: Record "Sales Header";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SpfyLegacyReturnMgt: Codeunit "NPR Spfy Legacy Return Mgt.";
    begin
        SpfyLegacyReturnMgt.ErrorIfAlreadyPosted(QueueRow);

        TempImportBuffer."Shopify Store Code" := QueueRow."Shopify Store Code";
        TempImportBuffer."Source Doc. Type" := QueueRow."Source Doc. Type";
        TempImportBuffer."Source Doc. ID" := QueueRow."Source Doc. ID";
        TempImportBuffer."Source Doc. Name" := QueueRow."Source Doc. Name";
        TempImportBuffer."Order Id" := QueueRow."Order Id";
        TempImportBuffer."Order No." := QueueRow."Order No.";
        TempImportBuffer."Sales Header Doc. No." := QueueRow."Sales Header Doc. No.";
        TempImportBuffer.Insert();
        _RefundImport.Import(TempImportBuffer, SalesHeader);

        case TempImportBuffer.Outcome of
            TempImportBuffer.Outcome::"Already Posted":
                begin
                    QueueRow."Posted Doc. No." := TempImportBuffer."Posted Doc. No.";
                    QueueRow.Modify();
                    exit;
                end;
            TempImportBuffer.Outcome::Waiting,
            TempImportBuffer.Outcome::"Nothing to Credit":
                begin
                    if TempImportBuffer."Detail Derived" then
                        CopyDerivedFields(TempImportBuffer, QueueRow);
                    SetOutcome(QueueRow, TempImportBuffer.Outcome, TempImportBuffer."Outcome Message");
                    exit;
                end;
            TempImportBuffer.Outcome::"Draft Adopted":
                begin
                    QueueRow."Sales Header Doc. No." := TempImportBuffer."Sales Header Doc. No.";
                    CopyDerivedFields(TempImportBuffer, QueueRow);
                    QueueRow.Modify();
                    Commit();
                end;
            TempImportBuffer.Outcome::"Draft Built":
                begin
                    QueueRow."Sales Header Doc. No." := TempImportBuffer."Sales Header Doc. No.";
                    QueueRow."Location Fallback Used" := TempImportBuffer."Location Fallback Used";
                    QueueRow."Outcome Note" := '';
                    CopyDerivedFields(TempImportBuffer, QueueRow);
                    QueueRow.Modify();
                    // The draft must survive a posting failure.
                    Commit();
                end;
        end;

        ShopifyStore.Get(QueueRow."Shopify Store Code");
        if ShopifyStore."Post Returns Automatically" then begin
            _RefundImport.PostDraft(SalesHeader);
            // Get, not Find: a page's filter may exclude the row the posting just marked Imported.
            QueueRow.Get(QueueRow."Entry No.");
        end;
    end;

    /// <summary>
    /// A refund that waits or has nothing to credit builds nothing; the row says why.
    /// </summary>
    local procedure SetOutcome(var QueueRow: Record "NPR Spfy NC Return Queue"; Outcome: Enum "NPR Spfy Refund Import Outcome"; OutcomeMessage: Text)
    begin
        case Outcome of
            Outcome::Waiting:
                QueueRow.Validate(Status, QueueRow.Status::Waiting);
            Outcome::"Nothing to Credit":
                QueueRow.Validate(Status, QueueRow.Status::"Nothing to Credit");
        end;
        QueueRow."Outcome Note" := CopyStr(OutcomeMessage, 1, MaxStrLen(QueueRow."Outcome Note"));
        QueueRow."Last Error" := '';
        QueueRow.Modify();
    end;

    local procedure CopyDerivedFields(TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; var QueueRow: Record "NPR Spfy NC Return Queue")
    begin
        QueueRow."Source Doc. Name" := TempImportBuffer."Source Doc. Name";
        QueueRow."Order No." := TempImportBuffer."Order No.";
        QueueRow."Not Restocked" := TempImportBuffer."Not Restocked";
    end;
}
