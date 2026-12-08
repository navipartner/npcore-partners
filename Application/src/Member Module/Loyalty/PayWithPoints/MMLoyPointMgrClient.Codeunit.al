codeunit 6151160 "NPR MM Loy. Point Mgr (Client)"
{
    Access = Internal;

    trigger OnRun()
    begin
    end;

    var
        NO_STORE_SETUP: Label 'Store %1, unit %2 - Loyalty store setup not found.';
        INVALID_XML: Label 'The returned XML is invalid:\\%1';
        TEXT_APPROVED: Label 'OK';
        TEXT_DECLINED: Label 'DECLINED';
        CUSTOMER_SIGNATURE: Label '(customer signature)';
        MERCHANT_COPY: Label '(merchant copy)';
        POINTS_EARNED: Label 'Points earned';
        POINTS_BURNED: Label 'Points spent';
        NEW_BALANCE: Label 'New balance';
        RequestFormatType: Option XML,JSON;


    procedure PrepareServiceRequest(var EFTTransactionRequest: Record "NPR EFT Transaction Request")
    var
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup";
        SoapAction: Text;
        ResponseMessage: Text;
        Request: Text;
    begin

        GetStoreSetup(EFTTransactionRequest."Register No.", ResponseMessage, LoyaltyStoreSetup);
        LoyaltyEndpointClient.Get(LoyaltyStoreSetup."Store Endpoint Code");
        LoyaltyEndpointClient.TestField(Type, LoyaltyEndpointClient.Type::LoyaltyServices);

#if not BC17
        if (TransformToRestApi(EFTTransactionRequest, LoyaltyEndpointClient, Request, ResponseMessage)) then begin
            EFTTransactionRequest.Successful := true;
            EFTTransactionRequest."Result Code" := 119;
            EFTTransactionRequest."Result Description" := 'Pending (Message Prepared)';
        end else
#endif        
            if (TransformToSoapAction(EFTTransactionRequest, SoapAction, Request, ResponseMessage)) then begin
                EFTTransactionRequest.Successful := true;
                EFTTransactionRequest."Result Code" := 119;
                EFTTransactionRequest."Result Description" := 'Pending (Message Prepared)';
            end else begin
                EFTTransactionRequest.Successful := false;
                EFTTransactionRequest."Result Code" := -199;
                EFTTransactionRequest."Result Description" := 'Unsupported Process Type.';
            end;

        EFTTransactionRequest.Modify();
        EFTTransactionRequest.Get(EFTTransactionRequest."Entry No.");
    end;

    procedure MakeServiceRequest(var EFTTransactionRequest: Record "NPR EFT Transaction Request")
    var
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup";
        MMMembershipSoapApi: Codeunit "NPR MMMembershipSoapApi";
        SoapAction: Text;
        ResponseMessage: Text;
        Request: Text;
        XmlRequestDoc: XmlDocument;
        XmlResponseDoc: XmlDocument;
        Success: Boolean;
    begin

        GetStoreSetup(EFTTransactionRequest."Register No.", ResponseMessage, LoyaltyStoreSetup);
        LoyaltyEndpointClient.Get(LoyaltyStoreSetup."Store Endpoint Code");
        LoyaltyEndpointClient.TestField(Type, LoyaltyEndpointClient.Type::LoyaltyServices);
#if not BC17
        if (TransformToRestApi(EFTTransactionRequest, LoyaltyEndpointClient, Request, ResponseMessage)) then begin
            Success := SendAndHandleRestApiRequest(LoyaltyEndpointClient, EFTTransactionRequest, Request, ResponseMessage);
            if (not Success) and (EFTTransactionRequest."Processing Type" = EFTTransactionRequest."Processing Type"::AUXILIARY) then
                AddToRetryQueue(EFTTransactionRequest, 'RegisterReceipt', Request, ResponseMessage);
        end else
#endif        
            if (TransformToSoapAction(EFTTransactionRequest, SoapAction, Request, ResponseMessage)) then begin
                XmlDocument.ReadFrom(Request, XmlRequestDoc);
                Success := MMMembershipSoapApi.WebServiceApi(LoyaltyEndpointClient, SoapAction, ResponseMessage, XmlRequestDoc, XmlResponseDoc);
                HandleWebServiceXMLResult(EFTTransactionRequest, Success, ResponseMessage, XmlResponseDoc);
                if (not Success) then
                    AddToRetryQueue(EFTTransactionRequest, SoapAction, Request, ResponseMessage);
            end else begin
                EFTTransactionRequest.Successful := false;
                EFTTransactionRequest."Result Code" := -199;
                EFTTransactionRequest."Result Description" := 'Unsupported Process Type.';
                EFTTransactionRequest."Result Display Text" := 'Unsupported Process Type.';
                EFTTransactionRequest.Modify();
            end;

        EFTTransactionRequest.Get(EFTTransactionRequest."Entry No.");
    end;

    local procedure AddToRetryQueue(EFTTransactionRequest: Record "NPR EFT Transaction Request"; SoapAction: Text; Request: Text; ResponseMessage: Text)
    var
        RetryRequest: Codeunit "NPR MM LoyaltyRetryQueueMgr";
        loyaltyReceiptRegistrationError: Label 'There was a problem registering the loyalty receipt. The transaction will be automatically reattempted.';
    begin
        if (RetryRequest.AddToQueue(EFTTransactionRequest, SoapAction, Request, ResponseMessage)) then begin
            if (GuiAllowed()) then
                Message(loyaltyReceiptRegistrationError);
        end else begin
            if (GuiAllowed()) then
                Message(ResponseMessage);
        end;

    end;

    local procedure TransformToSoapAction(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; var SoapAction: Text; var XmlText: Text; var ResponseText: Text) TransformOk: Boolean
    var
        IStream: InStream;
        OStream: OutStream;
    begin

        TransformOk := false;

        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::PAYMENT:
                TransformOk := TransformToReservePoints(EFTTransactionRequest, RequestFormatType::XML, SoapAction, XmlText, ResponseText);
            EFTTransactionRequest."Processing Type"::REFUND:
                TransformOk := TransformToReservePoints(EFTTransactionRequest, RequestFormatType::XML, SoapAction, XmlText, ResponseText);
            EFTTransactionRequest."Processing Type"::VOID:
                TransformOk := TransformToCancelPoints(EFTTransactionRequest, RequestFormatType::XML, SoapAction, XmlText, ResponseText);

            EFTTransactionRequest."Processing Type"::AUXILIARY:
                case EFTTransactionRequest."Auxiliary Operation ID" of
                    1:
                        begin
                            if ((EFTTransactionRequest."Receipt 2".HasValue()) and (EFTTransactionRequest."Result Code" = 119)) then begin
                                EFTTransactionRequest.CalcFields("Receipt 2");
                                EFTTransactionRequest."Receipt 2".CreateInStream(IStream);
                                IStream.Read(XmlText);
                                SoapAction := 'RegisterReceipt';
                                TransformOk := true;
                            end else begin
                                TransformOk := TransformToRegisterReceipt(EFTTransactionRequest, RequestFormatType::XML, SoapAction, XmlText, ResponseText);
                                if (TransformOk) then begin
                                    EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
                                    OStream.Write(XmlText);
                                end;
                            end;
                        end;
                end;
            else
                ResponseText := 'Processing type not supported.';
        end;

        exit(TransformOk);
    end;

    internal procedure HandleWebServiceXMLResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; ServiceSuccess: Boolean; ResponseMessage: Text; var XmlResponseDoc: XmlDocument)
    var
        OStream: OutStream;
    begin

        if (not ServiceSuccess) then begin
            EFTTransactionRequest.Successful := false;
            EFTTransactionRequest."External Result Known" := true;
            EFTTransactionRequest."Result Code" := -198;
            EFTTransactionRequest."Result Description" := 'WebService fault.';

            EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
            if (not XmlResponseDoc.WriteTo(OStream)) then;

            EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
            if (not XmlResponseDoc.WriteTo(OStream)) then;

            EFTTransactionRequest.Modify();
            exit;
        end;

        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::PAYMENT:
                HandleReservePointsResult(EFTTransactionRequest, XmlResponseDoc);
            EFTTransactionRequest."Processing Type"::REFUND:
                HandleReservePointsResult(EFTTransactionRequest, XmlResponseDoc);
            EFTTransactionRequest."Processing Type"::VOID:
                HandleCancelPointsResult(EFTTransactionRequest, XmlResponseDoc);
            EFTTransactionRequest."Processing Type"::AUXILIARY:
                case EFTTransactionRequest."Auxiliary Operation ID" of
                    1:
                        HandleRegisterSalesResult(EFTTransactionRequest, XmlResponseDoc);
                end;
            else
                ResponseMessage := 'Processing type not supported.';
        end;
    end;

    internal procedure HandleWebServiceJSONResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; ServiceSuccess: Boolean; ResponseMessage: Text; var WebResponse: HttpResponseMessage)
    var
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        Response: JsonObject;
        OStream: OutStream;
    begin
        if WebResponse.HttpStatusCode = 400 then  //use error message in response
            ServiceSuccess := true;
        if (not ServiceSuccess) then begin
            EFTTransactionRequest.Successful := false;
            EFTTransactionRequest."External Result Known" := true;
            EFTTransactionRequest."Result Code" := -198;
            EFTTransactionRequest."Result Description" := 'WebService fault.';
            if MembershipRestApi.GetResponseBody(WebResponse, Response) then begin

                EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
                if (not Response.WriteTo(OStream)) then;

                EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
                if (not Response.WriteTo(OStream)) then;
            end;

            EFTTransactionRequest.Modify();
            exit;
        end;

        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::PAYMENT:
                HandleReservePointsResult(EFTTransactionRequest, WebResponse);
            EFTTransactionRequest."Processing Type"::REFUND:
                HandleReservePointsResult(EFTTransactionRequest, WebResponse);
            EFTTransactionRequest."Processing Type"::VOID:
                HandleCancelPointsResult(EFTTransactionRequest, WebResponse);
            EFTTransactionRequest."Processing Type"::AUXILIARY:
                case EFTTransactionRequest."Auxiliary Operation ID" of
                    1:
                        HandleRegisterSalesResult(EFTTransactionRequest, WebResponse);
                end;
            else
                ResponseMessage := 'Processing type not supported.';
        end;
    end;

    procedure ValidateServiceRequest(EFTTransactionRequest: Record "NPR EFT Transaction Request"): Boolean
    var
        ResponseMessage: Text;
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        PaymentMethod: Record "NPR POS Payment Method";
    begin

        if (not GetStoreSetup(EFTTransactionRequest."Register No.", ResponseMessage, LoyaltyStoreSetup)) then begin
            EFTTransactionRequest.Successful := false;
            EFTTransactionRequest."Result Code" := -9150;
            EFTTransactionRequest."Result Description" := CopyStr(ResponseMessage, 1, MaxStrLen(EFTTransactionRequest."Result Description"));
            EFTTransactionRequest.Modify();
            exit(false);
        end;

        if (not LoyaltyStoreSetup."Accept Client Transactions") then begin
            EFTTransactionRequest.Successful := false;
            EFTTransactionRequest."Result Code" := -9152;
            EFTTransactionRequest."Result Description" := CopyStr('Not enabled.', 1, MaxStrLen(EFTTransactionRequest."Result Description"));
            EFTTransactionRequest.Modify();
            exit(false);
        end;

        LoyaltyStoreSetup.TestField("POS Payment Method Code");
        PaymentMethod.Get(LoyaltyStoreSetup."POS Payment Method Code");
        PaymentMethod.TestField("Currency Code");

        exit(true);
    end;

    local procedure GetAuthorization(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"; var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary)
    var
        POSSalesInfo: Record "NPR MM POS Sales Info";
    begin

        TmpTransactionAuthorization."Entry No." := 1;
        TmpTransactionAuthorization."POS Store Code" := LoyaltyStoreSetup."Store Code";
        TmpTransactionAuthorization."POS Unit Code" := LoyaltyStoreSetup."Unit Code";
        TmpTransactionAuthorization."Authorization Code" := LoyaltyStoreSetup."Authorization Code";
        TmpTransactionAuthorization."Card Number" := EFTTransactionRequest."Card Number";
        TmpTransactionAuthorization."Reference Number" := EFTTransactionRequest."Sales Ticket No.";
        TmpTransactionAuthorization."Foreign Transaction Id" := EFTTransactionRequest.Token;
        TmpTransactionAuthorization."Transaction Date" := EFTTransactionRequest."Transaction Date";
        TmpTransactionAuthorization."Transaction Time" := EFTTransactionRequest."Transaction Time";
        TmpTransactionAuthorization."Company Name" := CopyStr(DATABASE.CompanyName, 1, MaxStrLen(TmpTransactionAuthorization."Company Name"));
        TmpTransactionAuthorization."Retail Id" := EFTTransactionRequest."Sales ID";

        POSSalesInfo.SetFilter("Association Type", '=%1', POSSalesInfo."Association Type"::HEADER);
        POSSalesInfo.SetFilter("Receipt No.", '=%1', EFTTransactionRequest."Sales Ticket No.");
        if (POSSalesInfo.FindFirst()) then
            TmpTransactionAuthorization."Card Number" := CopyStr(POSSalesInfo."Scanned Card Data", 1, MaxStrLen(TmpTransactionAuthorization."Card Number"));

        TmpTransactionAuthorization.Insert();
    end;

    local procedure TransformToRegisterReceipt(EFTTransactionRequest: Record "NPR EFT Transaction Request"; RequestFormat: Option XML,JSON; var SoapAction: Text; var Request: Text; var ResponseText: Text): Boolean
    var
        TempTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary;
        TempRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary;
        TempRegisterSalesLines: Record "NPR MM Reg. Sales Buffer" temporary;
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        SaleLinePOS: Record "NPR POS Sale Line";
        GeneralLedgerSetup: Record "General Ledger Setup";
        EFTTransactionRequest2: Record "NPR EFT Transaction Request";
        LoyaltyPointsPSPClient: Codeunit "NPR MM Loy. Point PSP (Client)";
        MembershipEvents: Codeunit "NPR MM Membership Events";
    begin

        if (not GetStoreSetup(EFTTransactionRequest."Register No.", ResponseText, LoyaltyStoreSetup)) then
            exit(false);

        GetAuthorization(EFTTransactionRequest, LoyaltyStoreSetup, TempTransactionAuthorization);
        GeneralLedgerSetup.Get();

        // Sales items are points rewarding        
        SaleLinePOS.SetFilter("Sales Ticket No.", '=%1', EFTTransactionRequest."Sales Ticket No.");
        SaleLinePOS.SetFilter("Line Type", '=%1', SaleLinePOS."Line Type"::Item);
        if (SaleLinePOS.FindSet()) then
            repeat
                TempRegisterSalesLines."Entry No." := TempRegisterSalesLines.Count() + 1;
                case (SaleLinePOS."Amount Including VAT" >= 0) of
                    true:
                        TempRegisterSalesLines.Type := TempRegisterSalesLines.Type::SALES;
                    false:
                        TempRegisterSalesLines.Type := TempRegisterSalesLines.Type::RETURN;
                end;
                TempRegisterSalesLines."Item No." := SaleLinePOS."No.";
                TempRegisterSalesLines."Variant Code" := SaleLinePOS."Variant Code";
                TempRegisterSalesLines.Description := SaleLinePOS.Description;
                TempRegisterSalesLines.Quantity := SaleLinePOS.Quantity;
                TempRegisterSalesLines."Total Amount" := SaleLinePOS."Amount Including VAT";

                if (SaleLinePOS."Currency Code" = '') then
                    SaleLinePOS."Currency Code" := GeneralLedgerSetup."LCY Code";
                TempRegisterSalesLines."Currency Code" := SaleLinePOS."Currency Code";

                TempRegisterSalesLines."Total Points" := EarnAmountToPoints(LoyaltyStoreSetup, TempRegisterSalesLines."Total Amount");
                MembershipEvents.OnAfterCalculatePoints(LoyaltyStoreSetup."Loyalty Setup Code", SaleLinePOS, TempRegisterSalesLines."Total Points");
                TempRegisterSalesLines."Retail Id" := SaleLinePOS.SystemId;

                TempRegisterSalesLines.Insert();
            until (SaleLinePOS.Next() = 0);

        EFTTransactionRequest2.SetCurrentKey("Sales Ticket No.");

        EFTTransactionRequest2.SetRange("Sales Ticket No.", EFTTransactionRequest."Sales Ticket No.");
        EFTTransactionRequest2.SetRange("Integration Type", LoyaltyPointsPSPClient.IntegrationName());
        EFTTransactionRequest2.SetFilter("Processing Type", '=%1|%2', EFTTransactionRequest2."Processing Type"::PAYMENT, EFTTransactionRequest2."Processing Type"::REFUND);
        EFTTransactionRequest2.SetFilter(Reversed, '=%1', false);
        if (EFTTransactionRequest2.FindSet()) then begin
            repeat
                TempRegisterPaymentLines.Init();
                TempRegisterPaymentLines."Entry No." := TempRegisterPaymentLines.Count() + 1;
                case (EFTTransactionRequest2."Processing Type") of
                    EFTTransactionRequest2."Processing Type"::PAYMENT:
                        TempRegisterPaymentLines.Type := TempRegisterPaymentLines.Type::PAYMENT;
                    EFTTransactionRequest2."Processing Type"::REFUND:
                        TempRegisterPaymentLines.Type := TempRegisterPaymentLines.Type::REFUND;
                end;
                TempRegisterPaymentLines.Description := EFTTransactionRequest2."POS Description";
#pragma warning disable AA0139
                // This should blow up if the Authorization number does not fit.
                TempRegisterPaymentLines."Authorization Code" := EFTTransactionRequest2."Authorisation Number";
#pragma warning restore
                TempRegisterPaymentLines."Currency Code" := EFTTransactionRequest2."Currency Code";
                TempRegisterPaymentLines."Total Points" := Round(EFTTransactionRequest2."Amount Output", 1);
                TempRegisterPaymentLines."Total Amount" := BurnPointsToAmount(LoyaltyStoreSetup, EFTTransactionRequest2."Amount Output");
                TempRegisterPaymentLines."Retail Id" := EFTTransactionRequest2."Sales Line ID";
                TempRegisterPaymentLines.Insert();
            until (EFTTransactionRequest2.Next() = 0);
        end;
        SoapAction := 'RegisterReceipt';
        case RequestFormat of
            RequestFormat::XML:
                Request := CreateRegisterSaleSoapXml(TempTransactionAuthorization, TempRegisterSalesLines, TempRegisterPaymentLines);
#if not BC17
            RequestFormat::JSON:
                Request := CreateRegisterSaleRestJson(TempTransactionAuthorization, TempRegisterSalesLines, TempRegisterPaymentLines);
#endif                
        end;
        exit(true);
    end;

    local procedure TransformToReservePoints(EFTTransactionRequest: Record "NPR EFT Transaction Request"; RequestFormat: Option XML,JSON; var SoapAction: Text; var Request: Text; var ResponseText: Text): Boolean
    var
        TempTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary;
        TempRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary;
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
    begin

        if (not GetStoreSetup(EFTTransactionRequest."Register No.", ResponseText, LoyaltyStoreSetup)) then
            exit(false);

        GetAuthorization(EFTTransactionRequest, LoyaltyStoreSetup, TempTransactionAuthorization);

        TempRegisterPaymentLines."Entry No." := 1;
        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::PAYMENT:
                TempRegisterPaymentLines.Type := TempRegisterPaymentLines.Type::PAYMENT;
            EFTTransactionRequest."Processing Type"::REFUND:
                TempRegisterPaymentLines.Type := TempRegisterPaymentLines.Type::REFUND;
            else
                TempRegisterPaymentLines.Type := TempRegisterPaymentLines.Type::NA;
        end;
        TempRegisterPaymentLines."Currency Code" := EFTTransactionRequest."Currency Code";
        TempRegisterPaymentLines."Total Amount" := BurnPointsToAmount(LoyaltyStoreSetup, EFTTransactionRequest."Amount Input");
        TempRegisterPaymentLines."Total Points" := Round(EFTTransactionRequest."Amount Input", 1);
        TempRegisterPaymentLines.Description := CopyStr(EFTTransactionRequest."POS Description", 1, MaxStrLen(TempRegisterPaymentLines.Description));
        TempRegisterPaymentLines."Retail Id" := EFTTransactionRequest."Sales Line ID";
        TempRegisterPaymentLines.Insert();

        SoapAction := 'reservePoints';
        case RequestFormat of
            RequestFormat::XML:
                Request := CreateReservePointsSoapXml(TempTransactionAuthorization, TempRegisterPaymentLines);
#if not BC17
            RequestFormat::JSON:
                Request := CreateReservePointsRestJson(TempTransactionAuthorization, TempRegisterPaymentLines);
#endif
        end;
        exit(true);
    end;

    local procedure TransformToCancelPoints(EFTTransactionRequest: Record "NPR EFT Transaction Request"; RequestFormat: Option XML,JSON; var SoapAction: Text; var Request: Text; var ResponseText: Text): Boolean
    var
        TempTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary;
        TempRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary;
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
    begin

        if (not GetStoreSetup(EFTTransactionRequest."Register No.", ResponseText, LoyaltyStoreSetup)) then
            exit(false);

        GetAuthorization(EFTTransactionRequest, LoyaltyStoreSetup, TempTransactionAuthorization);

        TempRegisterPaymentLines."Entry No." := 1;
        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::VOID:
                TempRegisterPaymentLines.Type := TempRegisterPaymentLines.Type::CANCEL_RESERVATION;
            else
                Error('Unsupported processing type.');
        end;
        TempRegisterPaymentLines."Currency Code" := EFTTransactionRequest."Currency Code";
        TempRegisterPaymentLines."Authorization Code" := CopyStr(EFTTransactionRequest."Authorisation Number", 1, MaxStrLen(TempRegisterPaymentLines."Authorization Code"));
        TempRegisterPaymentLines."Total Amount" := 0;
        TempRegisterPaymentLines."Total Points" := 0;
        TempRegisterPaymentLines.Description := CopyStr(StrSubstNo('Void reservation by %1', UserId()), 1, MaxStrLen(TempRegisterPaymentLines.Description));
        TempRegisterPaymentLines."Retail Id" := EFTTransactionRequest."Sales Line ID";
        TempRegisterPaymentLines.Insert();

        SoapAction := 'cancelReservePoints';
        case RequestFormat of
            RequestFormat::XML:
                Request := CreateCancelReservePointsSoapXml(TempTransactionAuthorization, TempRegisterPaymentLines);
#if not BC17
            RequestFormat::JSON:
                Request := CreateCancelReservePointsRestJson(TempRegisterPaymentLines);
#endif                
        end;
        exit(true);
    end;

    local procedure HandleReservePointsResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; var XmlResponseDoc: XmlDocument)
    var
        NpXmlDomMgt: Codeunit "NPR NpXml Dom Mgt.";
        Element: XmlElement;
        PointsNode: XmlNode;
        ResponseMessageNode: XmlNode;
        OStream: OutStream;
        ResponseCode: Text;
        ResponseMessage: Text;
        MessageCode: Text;
        AuthorizationCode: Text;
        ReferenceNumber: Text;
        NewBalance: Text;
        ElementPath: Text;
        ReceiptText: Text;
        XmlAsText: Text;
        XmlDomMgt: Codeunit "XML DOM Management";
    begin


        XmlResponseDoc.WriteTo(XmlAsText);
        XmlAsText := XmlDomMgt.RemoveNameSpaces(XmlAsText);
        XmlDocument.ReadFrom(XmlAsText, XmlResponseDoc);

        if (not XmlResponseDoc.GetRoot(Element)) then
            Error(INVALID_XML, NpXmlDomMgt.PrettyPrintXml(XmlAsText));

        // Status
        ElementPath := '//Body/ReservePoints_Result/reservePoints/Response/';
        ResponseCode := NpXmlDomMgt.GetXmlText(Element, ElementPath + 'Status/ResponseCode', 10, true);
        ResponseMessage := NpXmlDomMgt.GetXmlText(Element, ElementPath + 'Status/ResponseMessage', 1000, true);

        NpXmlDomMgt.FindNode(Element.AsXmlNode(), '//Body/ReservePoints_Result/reservePoints/Response/Status/ResponseMessage', ResponseMessageNode);
        MessageCode := NpXmlDomMgt.GetXmlAttributeText(ResponseMessageNode, 'MessageCode', false);

        // Message payload
        NpXmlDomMgt.FindNode(Element.AsXmlNode(), '//Body/ReservePoints_Result/reservePoints/Response/Points', PointsNode);
        ReferenceNumber := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'ReferenceNumber', false);
        AuthorizationCode := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'AuthorizationNumber', false);
        NewBalance := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'NewPointBalance', false);

        EFTTransactionRequest.Successful := (UpperCase(ResponseCode) = 'OK');
        FinalizeTransactionRequest(EFTTransactionRequest, MessageCode, ResponseMessage, AuthorizationCode, ReferenceNumber);
        EFTTransactionRequest.Modify();
        Commit();

        ReceiptText := CreateReservePointsSlip(EFTTransactionRequest, 0);
        EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        if (EFTTransactionRequest."Processing Type" = EFTTransactionRequest."Processing Type"::REFUND) then
            if (EFTTransactionRequest.Successful) then
                ReceiptText := CreateReservePointsSlip(EFTTransactionRequest, 1);

        EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest.Modify();
    end;

    local procedure HandleReservePointsResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; var WebResponse: HttpResponseMessage)
    var
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonHelper: Codeunit "NPR Json Helper";
        Response: JsonObject;
        ResponseCode: Text;
        ResponseMessage: Text;
        AuthorizationCode: Text;
        ReceiptText: Text;
        OStream: OutStream;
    begin
        if GetJsonResponse(WebResponse, Response, ResponseCode, ResponseMessage) then
            if WebResponse.IsSuccessStatusCode then begin
                AuthorizationCode := JsonHelper.GetJText(Response.AsToken(), 'authorizationCode', false);
                if AuthorizationCode = '' then
                    ResponseMessage := MembershipRestApi.InvalidJsonResponseError(Response);
            end;
        EFTTransactionRequest.Successful := WebResponse.IsSuccessStatusCode() and (AuthorizationCode <> '');
        FinalizeTransactionRequest(EFTTransactionRequest, ResponseCode, ResponseMessage, AuthorizationCode, '');
        EFTTransactionRequest.Modify();
        Commit();

        ReceiptText := CreateReservePointsSlip(EFTTransactionRequest, 0);
        EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        if (EFTTransactionRequest."Processing Type" = EFTTransactionRequest."Processing Type"::REFUND) then
            if (EFTTransactionRequest.Successful) then
                ReceiptText := CreateReservePointsSlip(EFTTransactionRequest, 1);

        EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest.Modify();
    end;

    local procedure HandleCancelPointsResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; var XmlResponseDoc: XmlDocument)
    var
        NpXmlDomMgt: Codeunit "NPR NpXml Dom Mgt.";
        Element: XmlElement;
        PointsNode: XmlNode;
        ResponseMessageNode: XmlNode;
        OStream: OutStream;
        ResponseCode: Text;
        ResponseMessage: Text;
        MessageCode: Text;
        AuthorizationCode: Text;
        ReferenceNumber: Text;
        NewBalance: Text;
        ElementPath: Text;
        ReceiptText: Text;
        XmlAsText: Text;
        XmlDomMgt: Codeunit "XML DOM Management";
    begin


        XmlResponseDoc.WriteTo(XmlAsText);
        XmlAsText := XmlDomMgt.RemoveNameSpaces(XmlAsText);
        XmlDocument.ReadFrom(XmlAsText, XmlResponseDoc);

        if (not XmlResponseDoc.GetRoot(Element)) then
            Error(INVALID_XML, NpXmlDomMgt.PrettyPrintXml(XmlAsText));

        // Status
        ElementPath := '//Body/CancelReservePoints_Result/cancelReservePoints/Response/';
        ResponseCode := NpXmlDomMgt.GetXmlText(Element, ElementPath + 'Status/ResponseCode', 10, true);
        ResponseMessage := NpXmlDomMgt.GetXmlText(Element, ElementPath + 'Status/ResponseMessage', 1000, true);

        NpXmlDomMgt.FindNode(Element.AsXmlNode(), '//Body/CancelReservePoints_Result/cancelReservePoints/Response/Status/ResponseMessage', ResponseMessageNode);
        MessageCode := NpXmlDomMgt.GetXmlAttributeText(ResponseMessageNode, 'MessageCode', false);

        // Message payload
        NpXmlDomMgt.FindNode(Element.AsXmlNode(), '//Body/CancelReservePoints_Result/cancelReservePoints/Response/Points', PointsNode);
        ReferenceNumber := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'ReferenceNumber', false);
        AuthorizationCode := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'AuthorizationNumber', false);
        NewBalance := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'NewPointBalance', false);

        EFTTransactionRequest.Successful := (UpperCase(ResponseCode) = 'OK');
        FinalizeTransactionRequest(EFTTransactionRequest, MessageCode, ResponseMessage, AuthorizationCode, ReferenceNumber);
        EFTTransactionRequest.Modify();
        Commit();

        ReceiptText := CreateReservePointsSlip(EFTTransactionRequest, 0);
        EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest.Modify();
    end;

    local procedure HandleCancelPointsResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; var WebResponse: HttpResponseMessage)
    var
        Response: JsonObject;
        ResponseCode: Text;
        ResponseMessage: Text;
        ReceiptText: Text;
        OStream: OutStream;
    begin
        GetJsonResponse(WebResponse, Response, ResponseCode, ResponseMessage);

        EFTTransactionRequest.Successful := WebResponse.IsSuccessStatusCode();
        FinalizeTransactionRequest(EFTTransactionRequest, ResponseCode, ResponseMessage, '', '');
        EFTTransactionRequest.Modify();
        Commit();

        ReceiptText := CreateReservePointsSlip(EFTTransactionRequest, 0);
        EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest.Modify();
    end;

    local procedure HandleRegisterSalesResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; var XmlResponseDoc: XmlDocument)
    var
        NpXmlDomMgt: Codeunit "NPR NpXml Dom Mgt.";
        XmlDomMgt: Codeunit "XML DOM Management";
        Element: XmlElement;
        PointsNode: XmlNode;
        ResponseMessageNode: XmlNode;
        ResponseCode: Text;
        ResponseMessage: Text;
        MessageCode: Text;
        AuthorizationCode: Text;
        ReferenceNumber: Text;
        ElementPath: Text;
        NewBalance: Integer;
        PointsEarned: Integer;
        PointsSpent: Integer;
        ReceiptText: Text;
        OStream: OutStream;
        XmlAsText: Text;
    begin

        XmlResponseDoc.WriteTo(XmlAsText);
        XmlAsText := XmlDomMgt.RemoveNameSpaces(XmlAsText);
        XmlDocument.ReadFrom(XmlAsText, XmlResponseDoc);

        if (not XmlResponseDoc.GetRoot(Element)) then
            Error(INVALID_XML, NpXmlDomMgt.PrettyPrintXml(XmlAsText));

        // Status
        ElementPath := '//Body/RegisterSale_Result/registerSale/Response/';
        ResponseCode := NpXmlDomMgt.GetXmlText(Element, ElementPath + 'Status/ResponseCode', 10, true);
        ResponseMessage := NpXmlDomMgt.GetXmlText(Element, ElementPath + 'Status/ResponseMessage', 1000, true);

        NpXmlDomMgt.FindNode(Element.AsXmlNode(), '//Body/RegisterSale_Result/registerSale/Response/Status/ResponseMessage', ResponseMessageNode);
        MessageCode := NpXmlDomMgt.GetXmlAttributeText(ResponseMessageNode, 'MessageCode', false);

        // Message payload
        NpXmlDomMgt.FindNode(Element.AsXmlNode(), '//Body/RegisterSale_Result/registerSale/Response/Points', PointsNode);
        ReferenceNumber := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'ReferenceNumber', false);
        AuthorizationCode := NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'AuthorizationNumber', false);

        EFTTransactionRequest.Successful := (UpperCase(ResponseCode) = 'OK');
        FinalizeTransactionRequest(EFTTransactionRequest, MessageCode, ResponseMessage, AuthorizationCode, ReferenceNumber);
        EFTTransactionRequest.Modify();
        Commit();

        if (not EvaluateToInteger(PointsEarned, NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'PointsEarned', false))) then
            PointsEarned := 0;

        if (not EvaluateToInteger(PointsSpent, NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'PointsSpent', false))) then
            PointsSpent := 0;

        if (not EvaluateToInteger(NewBalance, NpXmlDomMgt.GetXmlAttributeText(PointsNode, 'NewPointBalance', false))) then
            NewBalance := 0;

        ReceiptText := CreateRegisterPointsSlip(EFTTransactionRequest, 0, PointsEarned, PointsSpent, NewBalance);
        EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest.Modify();
        Commit();

    end;

    local procedure HandleRegisterSalesResult(EFTTransactionRequest: Record "NPR EFT Transaction Request"; var WebResponse: HttpResponseMessage)
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Response: JsonObject;
        ResponseCode: Text;
        ResponseMessage: Text;
        NewBalance: Integer;
        PointsEarned: Integer;
        PointsSpent: Integer;
        ReceiptText: Text;
        OStream: OutStream;
    begin
        GetJsonResponse(WebResponse, Response, ResponseCode, ResponseMessage);
        EFTTransactionRequest.Successful := WebResponse.IsSuccessStatusCode();
        FinalizeTransactionRequest(EFTTransactionRequest, ResponseCode, ResponseMessage, '', '');
        EFTTransactionRequest.Modify();
        Commit();
        PointsEarned := JsonHelper.GetJInteger(Response.AsToken(), 'pointsEarned', false);
        PointsSpent := JsonHelper.GetJInteger(Response.AsToken(), 'pointsCaptured', false);
        NewBalance := JsonHelper.GetJInteger(Response.AsToken(), 'newBalance', false);

        ReceiptText := CreateRegisterPointsSlip(EFTTransactionRequest, 0, PointsEarned, PointsSpent, NewBalance);
        EFTTransactionRequest."Receipt 1".CreateOutStream(OStream);
        OStream.Write(ReceiptText);

        EFTTransactionRequest.Modify();
        Commit();

    end;

    local procedure FinalizeTransactionRequest(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; MessageCode: Text; ResponseMessage: Text; AuthorizationCode: Text; ReferenceNumber: Text)
    var
        OStream: OutStream;
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        POSPaymentMethod: Record "NPR POS Payment Method";
        CardNumberLbl: Label '%1%2', Locked = true;
    begin

        if (not EFTTransactionRequest.Successful) then begin
            if (not Evaluate(EFTTransactionRequest."Result Code", MessageCode)) then
                EFTTransactionRequest."Result Code" := -99;
            EFTTransactionRequest."Result Description" := TEXT_DECLINED;
            EFTTransactionRequest."Result Display Text" := CopyStr(ResponseMessage, 1, MaxStrLen(EFTTransactionRequest."Result Display Text"));

            EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
            OStream.Write(ResponseMessage);
        end;

        if (EFTTransactionRequest.Successful) then begin

            GetStoreSetup(EFTTransactionRequest."Register No.", ResponseMessage, LoyaltyStoreSetup);
            POSPaymentMethod.Get(LoyaltyStoreSetup."POS Payment Method Code");

            if (POSPaymentMethod."Fixed Rate" = 0) then
                POSPaymentMethod."Fixed Rate" := 100;

            EFTTransactionRequest."Result Code" := 10;
            EFTTransactionRequest."Result Description" := TEXT_APPROVED;
            EFTTransactionRequest."Result Display Text" := TEXT_APPROVED;

            EFTTransactionRequest."Result Amount" := EFTTransactionRequest."Amount Input" * POSPaymentMethod."Fixed Rate" / 100;
            EFTTransactionRequest."Amount Output" := EFTTransactionRequest."Amount Input";
#pragma warning disable AA0139
            // This should blow up if there is spill overflow
            EFTTransactionRequest."Authorisation Number" := AuthorizationCode;
            EFTTransactionRequest."Reference Number Output" := ReferenceNumber;
#pragma warning restore
        end;

        EFTTransactionRequest.Finished := CurrentDateTime();
        EFTTransactionRequest."Card Number" := StrSubstNo(CardNumberLbl,
                                               CopyStr('XXXXxxxxXXXXxxxxXXXXxxxx', 1, StrLen(EFTTransactionRequest."Card Number") - 2),
                                               CopyStr(EFTTransactionRequest."Card Number", StrLen(EFTTransactionRequest."Card Number") - 1));

        EFTTransactionRequest."External Result Known" := true;
    end;

    local procedure CreateReservePointsSlip(EFTTransactionRequest: Record "NPR EFT Transaction Request"; ReceiptType: Option CUSTOMER,MERCHANT) ReceiptText: Text
    var
        CreditCardTransaction: Record "NPR EFT Receipt";
        POSUnit: Record "NPR POS Unit";
        TicketWidth: Integer;
        Separator: Text;
        LastNChars: Integer;
        AIDLbl: Label 'AID: ', Locked = true;
        REFLbl: Label 'REF: ', Locked = true;
        PlaceHolder1Lbl: Label '%1 (%2)', Locked = true;
        PlaceHolder2Lbl: Label '%1 %2', Locked = true;
        PlaceHolder3Lbl: Label '%1 / %2 / %3', Locked = true;
    begin

        TicketWidth := 28;
        Separator := PadStr('', TicketWidth, '-');

        POSUnit.Get(EFTTransactionRequest."Register No.");
        CreditCardTransaction.SetCurrentKey("Register No.", "Sales Ticket No.", "Entry No.");
        CreditCardTransaction.SetFilter("Register No.", '=%1', POSUnit."No.");
        CreditCardTransaction.SetFilter("Sales Ticket No.", '=%1', EFTTransactionRequest."Sales Ticket No.");
        if (CreditCardTransaction.FindLast()) then; // Prime entry number field

        CreditCardTransaction."Register No." := EFTTransactionRequest."Register No.";
        CreditCardTransaction."Sales Ticket No." := EFTTransactionRequest."Sales Ticket No.";
        CreditCardTransaction.Date := EFTTransactionRequest."Transaction Date";
        CreditCardTransaction."Transaction Time" := EFTTransactionRequest."Transaction Time";
        CreditCardTransaction."EFT Trans. Request Entry No." := EFTTransactionRequest."Entry No.";
        if (EFTTransactionRequest."Initiated from Entry No." <> 0) then
            CreditCardTransaction."EFT Trans. Request Entry No." := EFTTransactionRequest."Initiated from Entry No.";
        CreditCardTransaction."Receipt No." := ReceiptType;

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth, EFTTransactionRequest."Card Name"));
        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        ReceiptText += WriteSlipLine(CreditCardTransaction, Separator);

        ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth,
            Format(EFTTransactionRequest."Processing Type") + ' :',
            Format(EFTTransactionRequest."Amount Output")));

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');

        case StrLen(EFTTransactionRequest."Card Number") of
            1 .. 4:
                LastNChars := 1;
            5 .. 7:
                LastNChars := 3;
            8 .. 9:
                LastNChars := 5;
            else
                LastNChars := StrLen(EFTTransactionRequest."Card Number") - 7;
        end;

        if (StrLen(EFTTransactionRequest."Card Number") > 0) then
            ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth,
                EFTTransactionRequest.FieldCaption("Card Number") + ' :',
                CopyStr(EFTTransactionRequest."Card Number", LastNChars)));

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');

        if (EFTTransactionRequest.Successful) then begin
            ReceiptText += WriteSlipLine(CreditCardTransaction, StrSubstNo(AIDLbl + EFTTransactionRequest."Authorisation Number"));
            ReceiptText += WriteSlipLine(CreditCardTransaction, StrSubstNo(REFLbl + EFTTransactionRequest."Reference Number Output"));
            ReceiptText += WriteSlipLine(CreditCardTransaction, '');
            ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth,
              '****',
              TEXT_APPROVED));
        end;

        if (not EFTTransactionRequest.Successful) then begin
            ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth,
              '****',
              StrSubstNo(PlaceHolder1Lbl, TEXT_DECLINED, EFTTransactionRequest."Result Code")));
        end;

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');

        if (ReceiptType = ReceiptType::MERCHANT) then begin
            ReceiptText += WriteSlipLine(CreditCardTransaction, '');
            ReceiptText += WriteSlipLine(CreditCardTransaction, '');
            ReceiptText += WriteSlipLine(CreditCardTransaction, '');
            ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth, PadStr('', TicketWidth - 8, '_')));
            ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth, CUSTOMER_SIGNATURE));
            ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        end;

        ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth,
            StrSubstNo(PlaceHolder2Lbl,
              EFTTransactionRequest."Transaction Date",
              EFTTransactionRequest."Transaction Time")));

        ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth,
            StrSubstNo(PlaceHolder3Lbl,
              EFTTransactionRequest."Sales Ticket No.",
              POSUnit."POS Store Code",
              POSUnit."No.")));

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        if (ReceiptType = ReceiptType::MERCHANT) then begin
            ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth, MERCHANT_COPY));
        end;

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
    end;

    local procedure CreateRegisterPointsSlip(EFTTransactionRequest: Record "NPR EFT Transaction Request"; ReceiptType: Option CUSTOMER,MERCHANT; PointsEarned: Integer; PointsBurned: Integer; NewBalance: Integer) ReceiptText: Text
    var
        CreditCardTransaction: Record "NPR EFT Receipt";
        POSUnit: Record "NPR POS Unit";
        TicketWidth: Integer;
        Separator: Text;
        LastNChars: Integer;
        AIDLbl: Label 'AID: ', Locked = true;
        REFLbl: Label 'REF: ', Locked = true;
        PlaceHolderLbl: Label '(%1)', Locked = true;
        PlaceHolder2Lbl: Label '%1 %2', Locked = true;
        PlaceHolder3Lbl: Label '%1 / %2 / %3', Locked = true;
    begin

        TicketWidth := 28;
        Separator := PadStr('', TicketWidth, '-');

        POSUnit.Get(EFTTransactionRequest."Register No.");
        CreditCardTransaction.SetRange("Register No.", EFTTransactionRequest."Register No.");
        CreditCardTransaction.SetFilter("Sales Ticket No.", '=%1', EFTTransactionRequest."Sales Ticket No.");
        if (CreditCardTransaction.FindLast()) then; // Prime entry number field

        CreditCardTransaction."Register No." := EFTTransactionRequest."Register No.";
        CreditCardTransaction."Sales Ticket No." := EFTTransactionRequest."Sales Ticket No.";
        CreditCardTransaction.Date := EFTTransactionRequest."Transaction Date";
        CreditCardTransaction."Transaction Time" := EFTTransactionRequest."Transaction Time";
        CreditCardTransaction."EFT Trans. Request Entry No." := EFTTransactionRequest."Entry No.";
        if (EFTTransactionRequest."Initiated from Entry No." <> 0) then
            CreditCardTransaction."EFT Trans. Request Entry No." := EFTTransactionRequest."Initiated from Entry No.";
        CreditCardTransaction."Receipt No." := ReceiptType;

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth, EFTTransactionRequest."Card Name"));
        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        ReceiptText += WriteSlipLine(CreditCardTransaction, Separator);

        ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth, Format(EFTTransactionRequest."Auxiliary Operation Desc."), ''));
        ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth, POINTS_EARNED + ' :', Format(PointsEarned, 0, 9)));
        ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth, POINTS_BURNED + ' :', Format(PointsBurned, 0, 9)));
        ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth, NEW_BALANCE + ' :', Format(NewBalance, 0, 9)));
        ReceiptText += WriteSlipLine(CreditCardTransaction, '');

        if (not EFTTransactionRequest.Successful) then begin
            ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth,
              '****',
              StrSubstNo(PlaceHolderLbl, EFTTransactionRequest."Result Code")));
        end;

        case StrLen(EFTTransactionRequest."Card Number") of
            1 .. 4:
                LastNChars := 1;
            5 .. 7:
                LastNChars := 3;
            8 .. 9:
                LastNChars := 5;
            else
                LastNChars := StrLen(EFTTransactionRequest."Card Number") - 7;
        end;

        if (StrLen(EFTTransactionRequest."Card Number") > 0) then
            ReceiptText += WriteSlipLine(CreditCardTransaction, LeftRightText(TicketWidth,
                EFTTransactionRequest.FieldCaption("Card Number") + ' :',
                CopyStr(EFTTransactionRequest."Card Number", LastNChars)));

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');

        if (EFTTransactionRequest.Successful) then begin
            ReceiptText += WriteSlipLine(CreditCardTransaction, StrSubstNo(AIDLbl + EFTTransactionRequest."Authorisation Number"));
            ReceiptText += WriteSlipLine(CreditCardTransaction, StrSubstNo(REFLbl + EFTTransactionRequest."Reference Number Output"));
            ReceiptText += WriteSlipLine(CreditCardTransaction, '');
        end;

        if (not EFTTransactionRequest.Successful) then begin

        end;

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');

        ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth,
            StrSubstNo(PlaceHolder2Lbl,
              EFTTransactionRequest."Transaction Date",
              EFTTransactionRequest."Transaction Time")));

        ReceiptText += WriteSlipLine(CreditCardTransaction, CenterText(TicketWidth,
            StrSubstNo(PlaceHolder3Lbl,
              EFTTransactionRequest."Sales Ticket No.",
              POSUnit."POS Store Code",
              POSUnit."No.")));

        ReceiptText += WriteSlipLine(CreditCardTransaction, '');
    end;

    local procedure WriteSlipLine(var CreditCardTransaction: Record "NPR EFT Receipt"; LineText: Text): Text
    var
        EntryNo: Integer;
        CRLF: Text[2];
        PlaceHolderLbl: Label '%1%2', Locked = true;
    begin

        EntryNo := CreditCardTransaction."Entry No." + 1;

        CreditCardTransaction.Validate("Entry No.", EntryNo);
        CreditCardTransaction.Validate("Line No.", 0);
        CreditCardTransaction.Validate(Type, 0);
        CreditCardTransaction.Validate(Text, CopyStr(LineText, 1, MaxStrLen(CreditCardTransaction.Text)));
        CreditCardTransaction.Insert(true);

        CRLF[1] := 10;
        CRLF[2] := 13;
        exit(StrSubstNo(PlaceHolderLbl, LineText, CRLF));
    end;

    local procedure CenterText(Width: Integer; InText: Text) OutText: Text
    var
        PlaceHolderLbl: Label '%1%2', Locked = true;
    begin
        if (StrLen(InText) = 0) then
            exit(' ');

        InText := CopyStr(InText, 1, Width);

        OutText := StrSubstNo(PlaceHolderLbl,
          PadStr('', Round(Width / 2 - StrLen(InText) / 2, 1), ' '),
          CopyStr(InText, 1, Width));
    end;

    local procedure LeftRightText(Width: Integer; LeftText: Text; RightText: Text) OutText: Text
    var
        PlaceHolderLbl: Label '%1%2%3', Locked = true;
    begin
        if ((StrLen(LeftText) = 0) and (StrLen(RightText) = 0)) then
            exit(' ');

        if ((StrLen(LeftText) + StrLen(RightText)) > Width) then begin
            LeftText := CopyStr(LeftText, 1, Round(Width / 2, 1));
            RightText := CopyStr(RightText, 1, Round(Width / 2, 1));
        end;

        OutText := StrSubstNo(PlaceHolderLbl,
          LeftText,
          PadStr('', Round(Width - StrLen(LeftText) - StrLen(RightText), 1), ' '),
          RightText);
    end;

    local procedure EarnAmountToPoints(LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"; Amount: Decimal) Points: Integer
    var
        LoyaltySetup: Record "NPR MM Loyalty Setup";
    begin

        LoyaltySetup.Get(LoyaltyStoreSetup."Loyalty Setup Code");

        Points := Round(Amount * LoyaltySetup."Amount Factor", 1);
    end;

    local procedure BurnPointsToAmount(LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"; Points: Decimal) Amount: Decimal
    var
        PaymentMethod: Record "NPR POS Payment Method";
    begin

        PaymentMethod.Get(LoyaltyStoreSetup."POS Payment Method Code");

        Amount := Points * (PaymentMethod."Fixed Rate" / 100);
    end;

    procedure AssignLoyaltyInformation(var EFTTransactionRequest: Record "NPR EFT Transaction Request") CardInfo: Boolean
    var
        POSSalesInfo: Record "NPR MM POS Sales Info";
        Membership: Record "NPR MM Membership";
        MembershipSetup: Record "NPR MM Membership Setup";
        LoyaltySetup: Record "NPR MM Loyalty Setup";
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        POSPaymentMethod: Record "NPR POS Payment Method";
        ResponseMessage: Text;
    begin

        if not (GetStoreSetup(EFTTransactionRequest."Register No.", ResponseMessage, LoyaltyStoreSetup)) then
            exit(false);

        if (not LoyaltyStoreSetup."Accept Client Transactions") then
            exit(false);

        if (LoyaltyStoreSetup."POS Payment Method Code" = '') then
            exit(false);

        if (not POSPaymentMethod.Get(LoyaltyStoreSetup."POS Payment Method Code")) then
            exit(false);

        POSSalesInfo.SetFilter("Association Type", '=%1', POSSalesInfo."Association Type"::HEADER);
        POSSalesInfo.SetFilter("Receipt No.", '=%1', EFTTransactionRequest."Sales Ticket No.");

        CardInfo := POSSalesInfo.FindFirst();
        if (CardInfo) then begin
            EFTTransactionRequest."Card Number" := CopyStr(POSSalesInfo."Scanned Card Data", 1, MaxStrLen(EFTTransactionRequest."Card Number"));
            EFTTransactionRequest."Track Presence Input" := EFTTransactionRequest."Track Presence Input"::"Manually Entered";

            if (not Membership.Get(POSSalesInfo."Membership Entry No.")) then
                exit(false);

            if (not MembershipSetup.Get(Membership."Membership Code")) then
                exit(false);

            EFTTransactionRequest."Card Name" := CopyStr(LoyaltySetup.Description, 1, MaxStrLen(EFTTransactionRequest."Card Name"));
        end;

        EFTTransactionRequest."Currency Code" := POSPaymentMethod."Currency Code";

        exit(CardInfo);
    end;

    procedure GetStoreSetup(PosUnitNo: Code[10]; var ResponseText: Text; var LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"): Boolean
    var
        POSUnit: Record "NPR POS Unit";
    begin

        POSUnit.Get(PosUnitNo);
        if (not LoyaltyStoreSetup.Get('', POSUnit."POS Store Code", PosUnitNo)) then
            if (not LoyaltyStoreSetup.Get('', POSUnit."POS Store Code", '')) then
                if (not LoyaltyStoreSetup.Get()) then begin
                    ResponseText := StrSubstNo(NO_STORE_SETUP, POSUnit."POS Store Code", PosUnitNo);
                    exit(false);
                end;

        exit(true);
    end;

    internal procedure GetReservationClientSetup(POSStoreCode: Code[10]; POSUnitCode: Code[10]; var LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"): Boolean
    begin
        if not LoyaltyStoreSetup.Get('', POSStoreCode, POSUnitCode) then
            if not LoyaltyStoreSetup.Get('', POSStoreCode, '') then
                if not LoyaltyStoreSetup.Get() then
                    exit(false);

        if LoyaltyStoreSetup.Setup = LoyaltyStoreSetup.Setup::SERVER then
            exit(false);

        if LoyaltyStoreSetup."Store Endpoint Code" = '' then
            exit(false);

        exit(true);
    end;

    internal procedure ReservePoints(LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"; MembershipSystemId: Guid; CardNumber: Text[100]; POSStoreCode: Code[10]; POSUnitCode: Code[10]; BusinessUnit: Text[80]; ReferenceNo: Code[20]; RequestId: Text[50]; Points: Integer; ReservationType: Text; Reason: Text[100]; ExpiresAt: DateTime): Text[40]
    var
        LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup";
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonHelper: Codeunit "NPR Json Helper";
        JsonBuilder: Codeunit "NPR Json Builder";
        JsonRequest: JsonObject;
        Response: JsonObject;
        WebResponse: HttpResponseMessage;
        ResponseMessage: Text;
        AuthorizationCode: Text[40];
        MembershipId: Guid;
        Path: Text;
        ReservationRequestErr: Label 'Unable to reserve loyalty points on remote server: %1', Comment = '%1 = response message';
    begin
        LoyaltyEndpointClient.Get(LoyaltyStoreSetup."Store Endpoint Code");
        MembershipId := ResolveMembershipId(LoyaltyEndpointClient, MembershipSystemId, CardNumber);

        JsonBuilder.StartObject()
            .AddProperty('requestId', RequestId)
            .AddProperty('externalReferenceNo', ReferenceNo)
            .AddProperty('externalSystemIdentifier', POSStoreCode)
            .AddProperty('externalSystemUserIdentifier', POSUnitCode)
            .AddProperty('externalBusinessUnitIdentifier', BusinessUnit)
            .AddProperty('pointsToReserve', Points)
            .AddProperty('type', ReservationType)
            .AddProperty('reason', Reason)
        .EndObject();
        JsonRequest.ReadFrom(JsonBuilder.BuildAsText());

        Path := StrSubstNo('/membership/%1/points/reserve', Format(MembershipId, 0, 4));
        MembershipRestApi.WebServiceApi(LoyaltyEndpointClient, 'POST', Path, ResponseMessage, JsonRequest, WebResponse);
        if not MembershipRestApi.GetResponseBody(WebResponse, Response) then
            Error(ReservationRequestErr, MembershipRestApi.InvalidResponseError(WebResponse));

        if not WebResponse.IsSuccessStatusCode then
            Error(ReservationRequestErr, JsonHelper.GetJText(Response.AsToken(), 'message', false));

        AuthorizationCode := CopyStr(JsonHelper.GetJText(Response.AsToken(), 'authorizationCode', false), 1, MaxStrLen(AuthorizationCode));
        if AuthorizationCode = '' then
            Error(ReservationRequestErr, MembershipRestApi.InvalidJsonResponseError(Response));

        exit(AuthorizationCode);
    end;

    internal procedure CancelPointsReservation(LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup"; MembershipSystemId: Guid; CardNumber: Text[100]; AuthorizationCode: Text[40])
    var
        LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup";
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonHelper: Codeunit "NPR Json Helper";
        JsonRequest: JsonObject;
        Response: JsonObject;
        WebResponse: HttpResponseMessage;
        ResponseMessage: Text;
        MembershipId: Guid;
        Path: Text;
        CancellationRequestErr: Label 'Unable to cancel the loyalty points reservation on remote server: %1', Comment = '%1 = response message';
    begin
        LoyaltyEndpointClient.Get(LoyaltyStoreSetup."Store Endpoint Code");
        MembershipId := ResolveMembershipId(LoyaltyEndpointClient, MembershipSystemId, CardNumber);

        JsonRequest.Add('authorizationCode', AuthorizationCode);

        Path := StrSubstNo('/membership/%1/points/reserve', Format(MembershipId, 0, 4));
        MembershipRestApi.WebServiceApi(LoyaltyEndpointClient, 'DELETE', Path, ResponseMessage, JsonRequest, WebResponse);
        if not WebResponse.IsSuccessStatusCode then begin
            if MembershipRestApi.GetResponseBody(WebResponse, Response) then
                Error(CancellationRequestErr, JsonHelper.GetJText(Response.AsToken(), 'message', false));
            Error(CancellationRequestErr, ResponseMessage);
        end;
    end;

    local procedure ResolveMembershipId(LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup"; MembershipSystemIdParam: Guid; CardNumber: Text[100]): Guid
    var
        Membership: Record "NPR MM Membership";
        MemberCard: Record "NPR MM Member Card";
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonHelper: Codeunit "NPR Json Helper";
        NotValidReason: Text;
        Response: JsonObject;
        RemoteMembershipId: Guid;
        MemberNotFoundOnRemoteErr: Label 'Unable to resolve the remote membership for the specified member card. Ensure the member card exists on the remote server.';
    begin
        Membership.GetBySystemId(MembershipSystemIdParam);
        if not IsNullGuid(Membership.ExternalMembershipSystemId) then
            exit(Membership.ExternalMembershipSystemId);

        if CardNumber = '' then begin
            MemberCard.SetCurrentKey("Membership Entry No.", "Member Entry No.");
            MemberCard.SetRange("Membership Entry No.", Membership."Entry No.");
            MemberCard.SetRange(Blocked, false);
            if MemberCard.FindFirst() then
                CardNumber := MemberCard."External Card No.";
        end;

        if CardNumber <> '' then
            if MembershipRestApi.GetRemoteCardWithDetails(LoyaltyEndpointClient, CardNumber, NotValidReason, Response) then
                if Evaluate(RemoteMembershipId, JsonHelper.GetJText(Response.AsToken(), 'card.membership.membershipId', false)) then
                    exit(RemoteMembershipId);

        Error(MemberNotFoundOnRemoteErr);
    end;

    local procedure EvaluateToInteger(var AsInteger: Integer; NumberAsText: Text): Boolean
    begin

        if (NumberAsText = '') then
            NumberAsText := '0';

        exit(Evaluate(AsInteger, NumberAsText, 9));
    end;

    local procedure CreateAuthorizationSection(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary) XmlText: Text
    var
        Xml1Lbl: Label '<PosCompanyName><![CDATA[%1]]></PosCompanyName>', Locked = true;
        Xml2Lbl: Label '<PosStoreCode><![CDATA[%1]]></PosStoreCode>', Locked = true;
        Xml3Lbl: Label '<PosUnitCode><![CDATA[%1]]></PosUnitCode>', Locked = true;
        Xml4Lbl: Label '<Token>%1</Token>', Locked = true;
        Xml5Lbl: Label '<ClientCardNumber><![CDATA[%1]]></ClientCardNumber>', Locked = true;
        Xml6Lbl: Label '<ReceiptNumber>%1</ReceiptNumber>', Locked = true;
        Xml7Lbl: Label '<TransactionId>%1</TransactionId>', Locked = true;
        Xml8Lbl: Label '<Date>%1</Date>', Locked = true;
        Xml9Lbl: Label '<Time>%1</Time>', Locked = true;
        XmlALbl: Label '<RetailId>%1</RetailId>', Locked = true;
    begin
        XmlText :=
        '<Authorization>' +
          StrSubstNo(Xml1Lbl, TmpTransactionAuthorization."Company Name") +
          StrSubstNo(Xml2Lbl, TmpTransactionAuthorization."POS Store Code") +
          StrSubstNo(Xml3Lbl, TmpTransactionAuthorization."POS Unit Code") +
          StrSubstNo(Xml4Lbl, TmpTransactionAuthorization."Authorization Code") +
          StrSubstNo(Xml5Lbl, TmpTransactionAuthorization."Card Number") +
          StrSubstNo(Xml6Lbl, TmpTransactionAuthorization."Reference Number") +
          StrSubstNo(Xml7Lbl, TmpTransactionAuthorization."Foreign Transaction Id") +
          StrSubstNo(Xml8Lbl, Format(TmpTransactionAuthorization."Transaction Date", 0, 9)) +
          StrSubstNo(Xml9Lbl, Format(TmpTransactionAuthorization."Transaction Time", 0, 9)) +
          StrSubstNo(XmlALbl, TmpTransactionAuthorization."Retail Id") +
        '</Authorization>';
    end;

    procedure CreateRegisterSalesEftTransaction(IntegrationName: Code[20]; SalePOS: Record "NPR POS Sale"; var EFTTransactionRequest: Record "NPR EFT Transaction Request"): Boolean
    var
        SaleLinePOS: Record "NPR POS Sale Line";
    begin
        SaleLinePOS.SetFilter("Sales Ticket No.", '=%1', SalePOS."Sales Ticket No.");
        SaleLinePOS.SetFilter("Line Type", '=%1', SaleLinePOS."Line Type"::Item);
        if SaleLinePOS.IsEmpty() then
            exit(false);

        EFTTransactionRequest."Entry No." := 0;
        EFTTransactionRequest.Token := CreateGuid();
        EFTTransactionRequest."User ID" := CopyStr(UserId(), 1, MaxStrLen(EFTTransactionRequest."User ID"));
        EFTTransactionRequest."Processing Type" := EFTTransactionRequest."Processing Type"::AUXILIARY;
        EFTTransactionRequest."Auxiliary Operation ID" := 1;
        EFTTransactionRequest."Auxiliary Operation Desc." := 'Register Receipt';

        EFTTransactionRequest."Integration Type" := IntegrationName;
        EFTTransactionRequest.Started := CurrentDateTime();
        EFTTransactionRequest."User ID" := EFTTransactionRequest."User ID";
        EFTTransactionRequest."Sales Ticket No." := SalePOS."Sales Ticket No.";
        EFTTransactionRequest."Sales Line No." := 0;
        EFTTransactionRequest."Register No." := SalePOS."Register No.";
        EFTTransactionRequest."POS Payment Type Code" := '';
        EFTTransactionRequest."Result Code" := 0;
        EFTTransactionRequest."Sales ID" := SalePOS.SystemId;

        EFTTransactionRequest."Transaction Date" := Today();
        EFTTransactionRequest."Transaction Time" := Time;
        EFTTransactionRequest.Started := CurrentDateTime();
        if (not AssignLoyaltyInformation(EFTTransactionRequest)) then
            exit(false);

        EFTTransactionRequest."Reference Number Input" := Format(EFTTransactionRequest."Entry No.", 0, 9);
        EFTTransactionRequest.Insert(true);

        exit(true);
    end;

    internal procedure CreateRegisterSaleTestXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterSaleLines: Record "NPR MM Reg. Sales Buffer" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    begin

        XmlText :=
            '<?xml version="1.0" encoding="UTF-8" standalone="no"?>' +
            '<RegisterSale xmlns="urn:microsoft-dynamics-nav/xmlports/x6151162">' +
            CreateRegisterSaleXml(TmpTransactionAuthorization, TmpRegisterSaleLines, TmpRegisterPaymentLines) +
            '</RegisterSale>';
    end;

    procedure CreateRegisterSaleSoapXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterSaleLines: Record "NPR MM Reg. Sales Buffer" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    begin

        XmlText :=
        '<?xml version="1.0" encoding="UTF-8" standalone="no"?>' +
        '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:loy="urn:microsoft-dynamics-schemas/codeunit/loyalty_services">' +
          '<soapenv:Header/>' +
          '<soapenv:Body>' +
            '<loy:RegisterSale>' +
              '<loy:registerSale>' +
        CreateRegisterSaleXml(TmpTransactionAuthorization, TmpRegisterSaleLines, TmpRegisterPaymentLines) +
              '</loy:registerSale>' +
            '</loy:RegisterSale>' +
          '</soapenv:Body>' +
        '</soapenv:Envelope>';
    end;

    local procedure CreateRegisterSaleXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterSaleLines: Record "NPR MM Reg. Sales Buffer" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    var
        XmlSalesLines: Text;
        XmlPaymentLines: Text;
        XmlSalesLinesLbl: Label '<Line Type="%1" ItemNumber="%2" VariantCode="%3" Quantity="%4" Description="%5" CurrencyCode="%6" Amount="%7" Points="%8" Id="%9"/>', Locked = true;
        XmlPaymentLinesLbl: Label '<Line Type="%1" Description="%2" CurrencyCode="%3" Amount="%4" Points="%5" AuthorizationCode="%6" Id="%7"/>', Locked = true;
    begin

        TmpTransactionAuthorization.FindFirst();

        if (TmpRegisterSaleLines.FindSet()) then
            repeat
                XmlSalesLines += StrSubstNo(XmlSalesLinesLbl,
                  Format(TmpRegisterSaleLines.Type, 0, 2),
                  TmpRegisterSaleLines."Item No.",
                  TmpRegisterSaleLines."Variant Code",
                  Format(TmpRegisterSaleLines.Quantity, 0, 9),
                  XmlSafe(TmpRegisterSaleLines.Description),
                  TmpRegisterSaleLines."Currency Code",
                  Format(TmpRegisterSaleLines."Total Amount", 0, 9),
                  Format(TmpRegisterSaleLines."Total Points", 0, 9),
                  TmpRegisterSaleLines."Retail Id");
            until (TmpRegisterSaleLines.Next() = 0);

        if (TmpRegisterPaymentLines.FindSet()) then
            repeat
                XmlPaymentLines += StrSubstNo(XmlPaymentLinesLbl,
                  Format(TmpRegisterPaymentLines.Type, 0, 2),
                  XmlSafe(TmpRegisterPaymentLines.Description),
                  TmpRegisterPaymentLines."Currency Code",
                  Format(TmpRegisterPaymentLines."Total Amount", 0, 9),
                  Format(TmpRegisterPaymentLines."Total Points", 0, 9),
                  TmpRegisterPaymentLines."Authorization Code",
                  TmpRegisterPaymentLines."Retail Id");
            until (TmpRegisterPaymentLines.Next() = 0);

        XmlText :=
        '<Request>' +
            CreateAuthorizationSection(TmpTransactionAuthorization) +
            '<Sales>' +
              XmlSalesLines +
            '</Sales>' +
            '<Payments>' +
              XmlPaymentLines +
            '</Payments>' +
        '</Request>';
    end;

    procedure CreateReservePointsTestXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    begin

        XmlText :=
        '<?xml version="1.0" encoding="UTF-8" standalone="no"?>' +
        '<ReservePoints  xmlns="urn:microsoft-dynamics-nav/xmlports/x6151163">' +
          CreateReservePointsXml(TmpTransactionAuthorization, TmpRegisterPaymentLines) +
        '</ReservePoints>';
    end;

    procedure CreateReservePointsSoapXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    begin

        XmlText :=
        '<?xml version="1.0" encoding="UTF-8" standalone="no"?>' +
        '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:loy="urn:microsoft-dynamics-schemas/codeunit/loyalty_services">' +
          '<soapenv:Header/>' +
          '<soapenv:Body>' +
            '<loy:ReservePoints>' +
              '<loy:reservePoints>' +
        CreateReservePointsXml(TmpTransactionAuthorization, TmpRegisterPaymentLines) +
              '</loy:reservePoints>' +
            '</loy:ReservePoints>' +
          '</soapenv:Body>' +
        '</soapenv:Envelope>';
    end;

    local procedure CreateReservePointsXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    var
        XmlReservationLines: Text;
        XmlReservationLinesLbl: Label '<Line Type="%1" Description="%2" CurrencyCode="%3" Amount="%4" Points="%5"/>', Locked = true;
    begin

        TmpTransactionAuthorization.FindFirst();

        if (TmpRegisterPaymentLines.FindSet()) then
            repeat
                XmlReservationLines += StrSubstNo(XmlReservationLinesLbl,
                  Format(TmpRegisterPaymentLines.Type, 0, 9),
                  XmlSafe(TmpRegisterPaymentLines.Description),
                  TmpRegisterPaymentLines."Currency Code",
                  Format(TmpRegisterPaymentLines."Total Amount", 0, 9),
                  Format(TmpRegisterPaymentLines."Total Points", 0, 9));
            until (TmpRegisterPaymentLines.Next() = 0);

        XmlText :=
        '<Request>' +
          CreateAuthorizationSection(TmpTransactionAuthorization) +
          '<Reservation>' +
            XmlReservationLines +
          '</Reservation>' +
        '</Request>';
    end;

    procedure CreateCancelReservePointsTestXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    begin

        XmlText :=
        '<?xml version="1.0" encoding="UTF-8" standalone="no"?>' +
        '<CancelReservePoints  xmlns="urn:microsoft-dynamics-nav/xmlports/x6014415">' +
          CreateCancelReservePointsXml(TmpTransactionAuthorization, TmpRegisterPaymentLines) +
        '</CancelReservePoints>';
    end;

    procedure CreateCancelReservePointsSoapXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    begin

        XmlText :=
        '<?xml version="1.0" encoding="UTF-8" standalone="no"?>' +
        '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:loy="urn:microsoft-dynamics-schemas/codeunit/loyalty_services">' +
          '<soapenv:Header/>' +
          '<soapenv:Body>' +
            '<loy:CancelReservePoints>' +
              '<loy:cancelReservePoints>' +
        CreateCancelReservePointsXml(TmpTransactionAuthorization, TmpRegisterPaymentLines) +
              '</loy:cancelReservePoints>' +
            '</loy:CancelReservePoints>' +
          '</soapenv:Body>' +
        '</soapenv:Envelope>';
    end;

    local procedure CreateCancelReservePointsXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TmpRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary) XmlText: Text
    var
        XmlCancelReservationLines: Text;
        XmlReservationLinesLbl: Label '<Line Type="%1" AuthorizationCode="%2"/>', Locked = true;
    begin

        TmpTransactionAuthorization.FindFirst();

        if (TmpRegisterPaymentLines.FindSet()) then
            repeat
                XmlCancelReservationLines += StrSubstNo(XmlReservationLinesLbl,
                  Format(TmpRegisterPaymentLines.Type, 0, 9),
                  Format(TmpRegisterPaymentLines."Authorization Code"));
            until (TmpRegisterPaymentLines.Next() = 0);

        XmlText :=
        '<Request>' +
          CreateAuthorizationSection(TmpTransactionAuthorization) +
          '<CancelReservation>' +
            XmlCancelReservationLines +
          '</CancelReservation>' +
        '</Request>';
    end;

    procedure CreateGetLoyaltyConfigurationSoapXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary) XmlText: Text
    begin

        XmlText :=
        '<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:loy="urn:microsoft-dynamics-schemas/codeunit/loyalty_services" xmlns:x61="urn:microsoft-dynamics-nav/xmlports/x6151160">' +
           '<soapenv:Header/>' +
           '<soapenv:Body>' +
              '<loy:GetLoyaltyConfiguration>' +
                 '<loy:getLoyaltyConfiguration>' +
                 CreateGetLoyaltyConfigurationXml(TmpTransactionAuthorization) +
                 '</loy:getLoyaltyConfiguration>' +
              '</loy:GetLoyaltyConfiguration>' +
           '</soapenv:Body>' +
        '</soapenv:Envelope>';
    end;

    local procedure CreateGetLoyaltyConfigurationXml(var TmpTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary) XmlText: Text
    begin

        XmlText :=
        '<x61:Request>' +
          CreateAuthorizationSection(TmpTransactionAuthorization) +
        '</x61:Request>';
    end;

    local procedure XmlSafe(InText: Text): Text
    begin
        exit(DelChr(InText, '<=>', '"<>&/'));
    end;

    internal procedure UseRestApi(LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup"): Boolean
    begin
#if BC17
        exit(false);
#else
        exit(LoyaltyEndpointClient."Rest Api Endpoint URI" <> '');
#endif        
    end;

#if not BC17
    local procedure TransformToRestApi(var EFTTransactionRequest: Record "NPR EFT Transaction Request"; LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup"; var Request: Text; var ResponseText: Text): Boolean
    var
        IStream: InStream;
        OStream: OutStream;
        DummySoapAction: Text;
        TransformOk: Boolean;
    begin
        if not UseRestApi(LoyaltyEndpointClient) then
            exit(false);
        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::PAYMENT:
                TransformOk := TransformToReservePoints(EFTTransactionRequest, RequestFormatType::JSON, DummySoapAction, Request, ResponseText);
            EFTTransactionRequest."Processing Type"::REFUND:
                TransformOk := TransformToReservePoints(EFTTransactionRequest, RequestFormatType::JSON, DummySoapAction, Request, ResponseText);
            EFTTransactionRequest."Processing Type"::VOID:
                TransformOk := TransformToCancelPoints(EFTTransactionRequest, RequestFormatType::JSON, DummySoapAction, Request, ResponseText);

            EFTTransactionRequest."Processing Type"::AUXILIARY:
                case EFTTransactionRequest."Auxiliary Operation ID" of
                    1:
                        begin
                            if ((EFTTransactionRequest."Receipt 2".HasValue()) and (EFTTransactionRequest."Result Code" = 119)) then begin
                                EFTTransactionRequest.CalcFields("Receipt 2");
                                EFTTransactionRequest."Receipt 2".CreateInStream(IStream);
                                IStream.Read(Request);
                                TransformOk := RequestIsJson(Request);
                            end else begin
                                TransformOk := TransformToRegisterReceipt(EFTTransactionRequest, RequestFormatType::JSON, DummySoapAction, Request, ResponseText);
                                if (TransformOk) then begin
                                    EFTTransactionRequest."Receipt 2".CreateOutStream(OStream);
                                    OStream.Write(Request);
                                end;
                            end;
                        end;
                end;
            else
                ResponseText := 'Processing type not supported.';
        end;

        exit(TransformOk);
    end;
#endif

#if not BC17
    internal procedure SendAndHandleRestApiRequest(LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup"; EFTTransactionRequest: Record "NPR EFT Transaction Request"; Request: Text; var ResponseMessage: Text): Boolean
    var
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonRequest: JsonObject;
        WebResponse: HttpResponseMessage;
        HttpMethod: Text;
        Path: Text;
        MembershipId: Guid;
        Success: Boolean;
    begin
        MembershipId := GetMembershipId(LoyaltyEndpointClient, EFTTransactionRequest);

        case EFTTransactionRequest."Processing Type" of
            EFTTransactionRequest."Processing Type"::PAYMENT, EFTTransactionRequest."Processing Type"::REFUND:
                begin
                    HttpMethod := 'POST';
                    Path := StrSubstNo('/membership/%1/points/reserve', Format(MembershipId, 0, 4));
                end;
            EFTTransactionRequest."Processing Type"::AUXILIARY:
                begin
                    HttpMethod := 'POST';
                    Path := StrSubstNo('/membership/%1/points', Format(MembershipId, 0, 4));
                end;
            EFTTransactionRequest."Processing Type"::VOID:
                begin
                    HttpMethod := 'DELETE';
                    Path := StrSubstNo('/membership/%1/points/reserve', Format(MembershipId, 0, 4));
                end;
        end;
        JsonRequest.ReadFrom(Request);
        Success := MembershipRestApi.WebServiceApi(LoyaltyEndpointClient, HttpMethod, Path, ResponseMessage, JsonRequest, WebResponse);
        HandleWebServiceJSONResult(EFTTransactionRequest, Success, ResponseMessage, WebResponse);
        exit(Success);
    end;
#endif

    [TryFunction]
    internal procedure RequestIsJson(Request: Text)
    var
        JObject: JsonObject;
    begin
        JObject.ReadFrom(Request);
    end;

#if not BC17
    local procedure CreateRegisterSaleRestJson(var TempTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TempRegisterSalesLine: Record "NPR MM Reg. Sales Buffer" temporary; var TempRegisterPaymentLine: Record "NPR MM Reg. Sales Buffer" temporary): Text
    var
        JsonBuilder: Codeunit "NPR Json Builder";
    begin
        JsonBuilder.StartObject()
            .AddProperty('requestId', TempTransactionAuthorization."Foreign Transaction Id")
            .AddProperty('externalReferenceNo', TempTransactionAuthorization."Reference Number")
            .AddProperty('externalSystemIdentifier', TempTransactionAuthorization."POS Store Code")
            .AddProperty('externalSystemUserIdentifier', TempTransactionAuthorization."POS Unit Code")
            .AddProperty('externalBusinessUnitIdentifier', TempTransactionAuthorization."Company Name");
        JsonBuilder.StartArray('items');
        if TempRegisterSalesLine.FindSet() then
            repeat
                JsonBuilder.AddObject(SaleLineToJson(JsonBuilder, TempRegisterSalesLine));
            until TempRegisterSalesLine.Next() = 0;
        JsonBuilder.EndArray();
        JsonBuilder.StartArray('reservations');
        if TempRegisterPaymentLine.FindSet() then
            repeat
                JsonBuilder.AddObject(PaymentLineToJson(JsonBuilder, TempRegisterPaymentLine));
            until TempRegisterPaymentLine.Next() = 0;
        JsonBuilder.EndArray();

        JsonBuilder.EndObject();
        exit(JsonBuilder.BuildAsText());
    end;
#endif
#if not BC17
    local procedure SaleLineToJson(JsonBuilder: Codeunit "NPR Json Builder"; var TempRegisterSalesLine: Record "NPR MM Reg. Sales Buffer" temporary): Codeunit "NPR Json Builder"
    begin
        JsonBuilder.StartObject()
            .addProperty('itemCode', TempRegisterSalesLine."Item No.")
            .AddProperty('pointsEarned', TempRegisterSalesLine."Total Points")
            .AddProperty('variantCode', TempRegisterSalesLine."Variant Code")
            .AddProperty('quantity', TempRegisterSalesLine.Quantity)
            .AddProperty('description', TempRegisterSalesLine.Description)
            .AddProperty('amountInclVAT', TempRegisterSalesLine."Total Amount")
        .EndObject();
        exit(JsonBuilder);
    end;
#endif
#if not BC17
    local procedure PaymentLineToJson(JsonBuilder: Codeunit "NPR Json Builder"; var TempRegisterPaymentLine: Record "NPR MM Reg. Sales Buffer" temporary): Codeunit "NPR Json Builder"
    begin
        if TempRegisterPaymentLine."Authorization Code" <> '' then
            JsonBuilder.StartObject()
                .AddProperty('authorizationCode', TempRegisterPaymentLine."Authorization Code")
            .EndObject();
        exit(JsonBuilder);
    end;
#endif
#if not BC17
    local procedure GetMembershipId(LoyaltyEndpointClient: Record "NPR MM NPR Remote Endp. Setup"; EFTTransactionRequest: Record "NPR EFT Transaction Request"): Guid
    var
        POSSalesInfo: Record "NPR MM POS Sales Info";
        Membership: Record "NPR MM Membership";
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonHelper: Codeunit "NPR Json Helper";
        NotValidReason: Text;
        Response: JsonObject;
        RemoteMembershipId: Guid;
    begin
        Membership.SetLoadFields(ExternalMembershipSystemId);
        POSSalesInfo.SetFilter("Association Type", '=%1', POSSalesInfo."Association Type"::HEADER);
        POSSalesInfo.SetFilter("Receipt No.", '=%1', EFTTransactionRequest."Sales Ticket No.");
        if (POSSalesInfo.FindFirst()) then
            if POSSalesInfo."Membership Entry No." <> 0 then
                if Membership.Get(POSSalesInfo."Membership Entry No.") then
                    if not IsNullGuid(Membership.ExternalMembershipSystemId) then
                        exit(Membership.ExternalMembershipSystemId);

        if MembershipRestApi.GetRemoteCardWithDetails(LoyaltyEndpointClient, EFTTransactionRequest."Card Number", NotValidReason, Response) then
            if Evaluate(RemoteMembershipId, JsonHelper.GetJText(Response.AsToken(), 'card.membership.membershipId', false)) then
                exit(RemoteMembershipId);
    end;
#endif
#if not BC17
    local procedure CreateReservePointsRestJson(var TempTransactionAuthorization: Record "NPR MM Loy. LedgerEntry (Srvr)" temporary; var TempRegisterPaymentLine: Record "NPR MM Reg. Sales Buffer" temporary): Text
    var
        JsonBuilder: Codeunit "NPR Json Builder";
        PointsToReserve: Integer;
    begin
        PointsToReserve := TempRegisterPaymentLine."Total Points";
        if TempRegisterPaymentLine.Type = TempRegisterPaymentLine.Type::REFUND then
            PointsToReserve := Abs(PointsToReserve);

        if TempRegisterPaymentLine.Description = '' then
            TempRegisterPaymentLine.Description := CopyStr(StrSubstNo('%1 %2', TempRegisterPaymentLine.Type, TempTransactionAuthorization."Reference Number"), 1, MaxStrLen(TempRegisterPaymentLine.Description));
        JsonBuilder.StartObject()
            .AddProperty('requestId', TempTransactionAuthorization."Foreign Transaction Id")
            .AddProperty('externalReferenceNo', TempTransactionAuthorization."Reference Number")
            .AddProperty('externalSystemIdentifier', TempTransactionAuthorization."POS Store Code")
            .AddProperty('externalSystemUserIdentifier', TempTransactionAuthorization."POS Unit Code")
            .AddProperty('externalBusinessUnitIdentifier', TempTransactionAuthorization."Company Name")
            .AddProperty('pointsToReserve', PointsToReserve)
            .AddProperty('type', AuthorizationType(TempRegisterPaymentLine))
            .AddProperty('reason', TempRegisterPaymentLine.Description)
        .EndObject();
        exit(JsonBuilder.BuildAsText());
    end;
#endif
#if not BC17
    local procedure AuthorizationType(RegisterPaymentLine: Record "NPR MM Reg. Sales Buffer"): Text
    begin
        case RegisterPaymentLine.Type of
            RegisterPaymentLine.Type::PAYMENT:
                exit('WITHDRAW');
            RegisterPaymentLine.Type::REFUND:
                exit('DEPOSIT');
        end;
    end;
#endif
#if not BC17
    local procedure CreateCancelReservePointsRestJson(var TempRegisterPaymentLines: Record "NPR MM Reg. Sales Buffer" temporary): Text
    var
        JsonBuilder: Codeunit "NPR Json Builder";
    begin
        JsonBuilder.StartObject()
            .AddProperty('authorizationCode', TempRegisterPaymentLines."Authorization Code")
        .EndObject();
        exit(JsonBuilder.BuildAsText());
    end;
#endif

    local procedure GetJsonResponse(var WebResponse: HttpResponseMessage; var Response: JsonObject; var ResponseCode: Text; var ResponseMessage: Text): Boolean
    var
        MembershipRestApi: Codeunit "NPR MMMembershipRestApi";
        JsonHelper: Codeunit "NPR Json Helper";
    begin
        if not MembershipRestApi.GetResponseBody(WebResponse, Response) then begin
            ResponseMessage := MembershipRestApi.InvalidResponseError(WebResponse);
            ResponseCode := Format(WebResponse.HttpStatusCode);
            exit(false);
        end;

        if not WebResponse.IsSuccessStatusCode then begin
            ResponseMessage := JsonHelper.GetJText(Response.AsToken(), 'message', false);
            SplitResponse(ResponseMessage, ResponseCode);
            if ResponseCode = '' then
                ResponseCode := Format(WebResponse.HttpStatusCode);
        end;
        exit(true);
    end;

    local procedure SplitResponse(var ResponseMessage: Text; var ResponseCode: Text)
    var
        Position: Integer;
        NumericValue: Integer;
    begin
        ResponseMessage := ResponseMessage.TrimStart(' ');
        Position := StrPos(ResponseMessage, ' ');
        if Position = 0 then
            exit;
        if not Evaluate(NumericValue, CopyStr(ResponseMessage, 1, Position - 1)) then
            exit;
        ResponseCode := CopyStr(ResponseMessage, 1, Position - 1);
        ResponseMessage := CopyStr(ResponseMessage, Position + 1);
    end;
}

