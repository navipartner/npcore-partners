#if not BC17
codeunit 6014528 "NPR Barcode Font Provider Mgt."
{
    var

        BarcodeFontProvider: Interface "Barcode Font Provider";

    procedure EncodeText(TextToEncode: Code[250]; BarcodeSombiology: Enum "Barcode Symbology"): Text;
    begin
        BarcodeFontProvider := Enum::"Barcode Font Provider"::IDAutomation1D;
        BarcodeFontProvider.ValidateInput(TextToEncode, BarcodeSombiology);
        exit(BarcodeFontProvider.EncodeFont(TextToEncode, BarcodeSombiology));
    end;

    procedure EncodeText(TextToEncode: Code[250]; BarcodeSombiology: Enum "Barcode Symbology"; BarcodeSetings: Record "Barcode Encode Settings"): Text;
    begin
        BarcodeFontProvider := Enum::"Barcode Font Provider"::IDAutomation1D;
        BarcodeFontProvider.ValidateInput(TextToEncode, BarcodeSombiology, BarcodeSetings);
        exit(BarcodeFontProvider.EncodeFont(TextToEncode, BarcodeSombiology, BarcodeSetings));
    end;

    procedure SetBarcodeSettings(CodeSet: Option "None","A","B","C"; AllowExtCharset: Boolean; EnableChecksum: Boolean; UseMod10: Boolean) BarCodeSettings: Record "Barcode Encode Settings" temporary
    begin
        BarCodeSettings.Init();
        BarCodeSettings."Code Set" := CodeSet;
        BarCodeSettings."Allow Extended Charset" := AllowExtCharset;
        BarCodeSettings."Enable Checksum" := EnableChecksum;
        BarCodeSettings."Use mod 10" := UseMod10;
    end;

    internal procedure SetBarcodeSimbiology(TextToEncode: Text) BarcodeSimbiology: Enum "Barcode Symbology"
    begin
        if IsValidEan13(TextToEncode) then
            exit(BarcodeSimbiology::"EAN-13")
        else
            exit(BarcodeSimbiology::Code39);
    end;

    [Obsolete('Use GenerateQRCodePng. The Azure Function is no longer called.', '2026-12-16')]
    procedure GenerateQRCodeAZ(DataToEncode: Text; ECCLevel: Text; EciMode: Text; ForceUTF8: Boolean; UTF8BOM: Boolean; PixelsPerModule: Integer): Text
    begin
        exit(GenerateQRCodePng(DataToEncode, ECCLevel, PixelsPerModule));
    end;

    procedure GenerateQRCodePng(DataToEncode: Text; ECCLevel: Text; PixelsPerModule: Integer): Text
    var
        TempBarcodeEncodeSettings2D: Record "Barcode Encode Settings 2D" temporary;
        QRCodeImage: Codeunit Image;
        TempBlob: Codeunit "Temp Blob";
        QRCodeInStream: InStream;
        BlankPngTok: Label 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR42mP4DwABAQEAHLCMmQAAAABJRU5ErkJggg==', Locked = true;
    begin
        if DataToEncode = '' then
            exit(BlankPngTok);
        TempBarcodeEncodeSettings2D.Init();
        case UpperCase(ECCLevel) of
            'L':
                TempBarcodeEncodeSettings2D."Error Correction Level" := TempBarcodeEncodeSettings2D."Error Correction Level"::Low;
            'Q':
                TempBarcodeEncodeSettings2D."Error Correction Level" := TempBarcodeEncodeSettings2D."Error Correction Level"::Quartile;
            'H':
                TempBarcodeEncodeSettings2D."Error Correction Level" := TempBarcodeEncodeSettings2D."Error Correction Level"::High;
            else
                TempBarcodeEncodeSettings2D."Error Correction Level" := TempBarcodeEncodeSettings2D."Error Correction Level"::Medium;
        end;
        TempBarcodeEncodeSettings2D."Module Size" := PixelsPerModule;
        if TempBarcodeEncodeSettings2D."Module Size" > 10 then
            TempBarcodeEncodeSettings2D."Module Size" := 10;
        TempBarcodeEncodeSettings2D."Quite Zone Width" := 4;
        TempBarcodeEncodeSettings2D."Code Page" := 65001;
        TempBlob := GenerateQRCodeImage(DataToEncode, TempBarcodeEncodeSettings2D);
        TempBlob.CreateInStream(QRCodeInStream);
        QRCodeImage.FromStream(QRCodeInStream);
        QRCodeImage.SetFormat(Enum::"Image Format"::Png);
        exit(QRCodeImage.ToBase64());
    end;

    local procedure GenerateQRCodeImage(DataToEncode: Text; BarcodeEncodeSettings2D: Record "Barcode Encode Settings 2D"): Codeunit "Temp Blob"
    var
        BarcodeImageProvider2D: Interface "Barcode Image Provider 2D";
    begin
        BarcodeImageProvider2D := Enum::"Barcode Image Provider 2D"::Dynamics2D;
        exit(BarcodeImageProvider2D.EncodeImage(DataToEncode, Enum::"Barcode Symbology 2D"::"QR-Code", BarcodeEncodeSettings2D));
    end;

    internal procedure GenerateQRCodeBase64(DataToEncode: Text; BarcodeEncodeSettings2D: Record "Barcode Encode Settings 2D"): Text
    var
        Base64Convert: Codeunit "Base64 Convert";
        TempBlob: Codeunit "Temp Blob";
        QRCodeInStream: InStream;
    begin
        TempBlob := GenerateQRCodeImage(DataToEncode, BarcodeEncodeSettings2D);
        TempBlob.CreateInStream(QRCodeInStream);
        exit(Base64Convert.ToBase64(QRCodeInStream));
    end;

    local procedure IsValidEan13(TextToEncode: Text): Boolean
    var
        TypeHelper: Codeunit "Type Helper";
    begin
        if StrLen(TextToEncode) <> 13 then
            exit(false);
        if not TypeHelper.IsNumeric(TextToEncode) then
            exit(false);
        exit(not (StrCheckSum(TextToEncode, '1313131313131') <> 0))
    end;

}
#endif
