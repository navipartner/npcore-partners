codeunit 6184698 "NPR POS Action QRViewDigRcpt B"
{
    Access = Internal;

    internal procedure PrepareQRCode(POSUnit: Record "NPR POS Unit"; var TimeoutIntervalSec: Integer; var ShowQRCodeOn: Enum "NPR Show QR Code On")
    var
        POSReceiptProfile: Record "NPR POS Receipt Profile";
    begin
        if not POSReceiptProfile.Get(POSUnit."POS Receipt Profile") then
            exit;

        if (POSReceiptProfile."QRCode Time Interval Enabled") and (POSReceiptProfile."QRCode Timeout Interval(sec.)" > 0) then
            TimeoutIntervalSec := POSReceiptProfile."QRCode Timeout Interval(sec.)";

        ShowQRCodeOn := POSReceiptProfile."Show QR Code On";
    end;

    internal procedure GenerateQRCode(QRCodeLink: Text) QRCode: Text
    var
        BarcodeFontProviderMgt: Codeunit "NPR Barcode Font Provider Mgt.";
    begin
        QRCode := BarcodeFontProviderMgt.GenerateQRCodePng(QRCodeLink, 'M', 2);
    end;
}
