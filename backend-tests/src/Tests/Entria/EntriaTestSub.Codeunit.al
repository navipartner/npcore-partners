#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 85261 "NPR Entria TestSub"
{
    // Injects platform errors into order imports. Also captures Item OnAfterModifyEvent state so the EntriaTests codeunit
    // can verify that the production webhook subscriber's guards would evaluate as
    // expected. See the file-level comment in "NPR Entria Tests" for why we do
    // not subscribe directly to the EntriaIntegrWebhooks publisher.
    EventSubscriberInstance = Manual;

    var
        _FailImport: Boolean;
        _OnAfterCalled: Boolean;
        _OnAfterCallCount: Integer;
        _OnAfterRecPrice: Decimal;
        _OnAfterXRecPrice: Decimal;
        _OnAfterXRecNo: Code[20];
        _OnAfterXRecLoaded: Boolean;
        _OnAfterRecEntriaProduct: Boolean;

    procedure Reset()
    begin
        Clear(_FailImport);
        _OnAfterCalled := false;
        _OnAfterCallCount := 0;
        _OnAfterRecPrice := 0;
        _OnAfterXRecPrice := 0;
        _OnAfterXRecNo := '';
        _OnAfterXRecLoaded := false;
        _OnAfterRecEntriaProduct := false;
    end;

    procedure WasOnAfterCalled(): Boolean
    begin
        exit(_OnAfterCalled);
    end;

    procedure GetOnAfterCallCount(): Integer
    begin
        exit(_OnAfterCallCount);
    end;

    procedure GetOnAfterRecPrice(): Decimal
    begin
        exit(_OnAfterRecPrice);
    end;

    procedure GetOnAfterXRecPrice(): Decimal
    begin
        exit(_OnAfterXRecPrice);
    end;

    procedure GetOnAfterXRecNo(): Code[20]
    begin
        exit(_OnAfterXRecNo);
    end;

    procedure GetOnAfterXRecLoaded(): Boolean
    begin
        exit(_OnAfterXRecLoaded);
    end;

    procedure GetOnAfterRecEntriaProduct(): Boolean
    begin
        exit(_OnAfterRecEntriaProduct);
    end;

    [EventSubscriber(ObjectType::Table, Database::Item, 'OnAfterModifyEvent', '', false, false)]
    local procedure CaptureAfterItemModify(var Rec: Record Item; var xRec: Record Item; RunTrigger: Boolean)
    var
        xItem: Record Item;
        ItemBeforeImage: Codeunit "NPR Item Before Image";
    begin
        _OnAfterCalled := true;
        _OnAfterCallCount += 1;
        _OnAfterRecPrice := Rec."Unit Price";
        // The production subscriber takes the old values from the before-image helper, so the mirror does the same.
        ItemBeforeImage.GetBeforeImage(Rec, xRec, xItem);
        _OnAfterXRecPrice := xItem."Unit Price";
        _OnAfterXRecNo := xItem."No.";
        _OnAfterXRecLoaded := xItem.AreFieldsLoaded("Unit Price");
        _OnAfterRecEntriaProduct := Rec."NPR Entria Product";
    end;

    procedure FailImportWithOverflow()
    begin
        _FailImport := true;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Entria Integration Events", 'OnAfterDeserializeEntriaOrderHeader', '', false, false)]
    local procedure FailOrderImport(RequestBody: JsonToken)
    begin
        if not _FailImport then
            exit;
        RaiseImportOverflow(RequestBody);
    end;

    local procedure RaiseImportOverflow(RequestBody: JsonToken)
    var
        PaymentReferenceToken: JsonToken;
        ShortReference: Text[250];
    begin
        RequestBody.SelectToken('payment_collections[0].payments[0].data.pspReference', PaymentReferenceToken);
#pragma warning disable AA0139
        ShortReference := PaymentReferenceToken.AsValue().AsText();
#pragma warning restore AA0139
    end;
}
#endif
