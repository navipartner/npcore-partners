#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248517 "NPR EcomCreateTicketImpl"
{
    Access = Internal;
    local procedure ValidateTicketLines(var EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        SetTicketLinesToProcessFilters(EcomSalesLine, EcomSalesHeader);
        if not EcomSalesLine.FindSet() then
            exit(false);

        repeat
            ValidateEcommerceTicketLine(EcomSalesHeader, EcomSalesLine);
            CheckIfLineCanBeProcessed(EcomSalesLine, EcomSalesHeader);
        until EcomSalesLine.Next() = 0;
        exit(true);
    end;

    internal procedure ValidateEcommerceTicketLine(var EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        ValidationLineErr: Label 'Ticket request validation failed for Ecommerce Line No. %1', Comment = '%1=Line No.';
    begin
        if not ValidTicketRequest(EcomSalesLine, EcomSalesHeader) then
            Error(ValidationLineErr, EcomSalesLine."Line No.");
    end;

    internal procedure CreateRequestsForTicketLines(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesHeader2: Record "NPR Ecom Sales Header";
        EcomSalesHeader3: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader2.ReadIsolation := EcomSalesHeader2.ReadIsolation::UpdLock;
        EcomSalesHeader2.Get(EcomSalesHeader.RecordId);
        if EcomSalesHeader2."Ticket Reservation Token" <> '' then
            exit; // already processed
        if not ValidateTicketLines(EcomSalesHeader2) then
            exit;
        CreateReservationRequestsForToken(EcomSalesHeader2);
        if EcomSalesHeader2."Ticket Reservation Token" = '' then
            exit; // No requests created

        EcomSalesHeader3.ReadIsolation := EcomSalesHeader3.ReadIsolation::UpdLock;
        EcomSalesHeader3.Get(EcomSalesHeader.RecordId);
        if EcomSalesHeader3."Ticket Reservation Token" <> '' then
            exit; // already processed by another session
        EcomSalesHeader3."Ticket Reservation Token" := EcomSalesHeader2."Ticket Reservation Token";
        EcomSalesHeader3.Modify(true);
        Commit();
    end;

    local procedure CreateReservationRequestsForToken(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        TicketWebServiceMgr: Codeunit "NPR TM Ticket WebService Mgr";
        LineNumbers: List of [Integer];
    begin
        SetTicketLinesToProcessFilters(EcomSalesLine, EcomSalesHeader);
        if not EcomSalesLine.FindSet(true) then
            exit;

        if EcomSalesHeader."Ticket Reservation Token" <> '' then
            exit; // Requests already created
        EcomSalesHeader."Ticket Reservation Token" := CopyStr(GenerateToken(EcomSalesHeader."Ticket Reservation Token"), 1, MaxStrLen(EcomSalesHeader."Ticket Reservation Token"));

        repeat
            if not TicketRequestExists(EcomSalesHeader, EcomSalesLine."Line No.") then begin
                EcomSalesLine."Ticket Reservation Line Id" := CreateReservationRequest(EcomSalesLine, EcomSalesHeader);
                EcomSalesLine.Modify();
            end;
            LineNumbers.Add(EcomSalesLine."Line No.");
        until EcomSalesLine.Next() = 0;

        if (LineNumbers.Count = 0) or (EcomSalesHeader."Ticket Reservation Token" = '') then
            exit;

        TicketWebServiceMgr.FinalizeTicketReservation(EcomSalesHeader."Ticket Reservation Token", LineNumbers);
        HandleFailedReservation(EcomSalesHeader."Ticket Reservation Token");
        UpdateExpiryTimeBasedOnCapturedStatus(EcomSalesHeader);
        UpdateTicketReservationAfterFinalize(EcomSalesHeader);
    end;

    local procedure HandleFailedReservation(Token: Text[100])
    var
        TicketResponse: Record "NPR TM Ticket Reserv. Resp.";
        ResponseStatusErr: Label 'Ticket reservation failed for Ext. Line Reference No. %1. Message: %2.', Comment = '%1=Ext. Line Reference No., %2=Response Message';
    begin
        TicketResponse.SetCurrentKey("Session Token ID");
        TicketResponse.SetRange("Session Token ID", Token);
        TicketResponse.SetRange(Status, false);
        if not TicketResponse.FindFirst() then
            exit;
        TicketRequestManager.DeleteReservationRequest(Token, true);
        Commit();
        Error(ResponseStatusErr, TicketResponse."Ext. Line Reference No.", TicketResponse."Response Message");
    end;

    internal procedure CheckIfLineCanBeProcessed(EcommSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.SetLoadFields("Creation Status");
        EcomSalesHeader.Get(EcommSalesLine."Document Entry No.");

        if EcomSalesHeader."Creation Status" = EcomSalesHeader."Creation Status"::Created then
            EcomSalesHeader.FieldError("Creation Status");

        if EcommSalesLine.Subtype <> EcommSalesLine.Subtype::Ticket then
            EcommSalesLine.FieldError(Subtype);

        if not EcommSalesLine.Captured then
            EcommSalesLine.FieldError(Captured);

        if (EcommSalesLine.Quantity = 0) then
            EcommSalesLine.FieldError(Quantity);

        if EcommSalesLine."Document Type" = EcommSalesLine."Document Type"::"Return Order" then
            EcommSalesLine.FieldError("Document Type");

        if EcommSalesLine."Virtual Item Process Status" = EcommSalesLine."Virtual Item Process Status"::Processed then
            EcommSalesLine.FieldError(EcommSalesLine."Virtual Item Process Status");
        IsTicketItem(EcommSalesLine."No.");
    end;

    local procedure TicketRequestExists(EcomSalesHeader: Record "NPR Ecom Sales Header"; LineNo: Integer): Boolean
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
    begin
        TicketRequest.SetCurrentKey("Session Token ID", "Ext. Line Reference No.");
        TicketRequest.SetFilter("Session Token ID", '=%1', EcomSalesHeader."Ticket Reservation Token");
        if LineNo <> 0 then
            TicketRequest.SetFilter("Ext. Line Reference No.", '%1', LineNo);
        exit(not TicketRequest.IsEmpty());
    end;

    local procedure IsTicketItem(ItemNo: Text[50])
    var
        Item: Record Item;
        ItemNoCode: Code[20];
    begin
        Evaluate(ItemNoCode, ItemNo);
        Item.SetLoadFields("NPR Ticket Type");
        Item.Get(ItemNoCode);
        Item.TestField("NPR Ticket Type");
    end;

    local procedure CreateReservationRequest(var EcommSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header") PrimarySystemId: Guid
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        TicketBOM: Record "NPR TM Ticket Admission BOM";
        Admission: Record "NPR TM Admission";
        ItemNoCode: Code[20];
    begin
#pragma warning disable AA0139
        Evaluate(ItemNoCode, EcommSalesLine."No.");
#pragma warning restore AA0139
        Clear(TicketRequest);
        TicketRequest."Session Token ID" := EcomSalesHeader."Ticket Reservation Token";
        TicketRequest."Request Status" := TicketRequest."Request Status"::WIP;
        TicketRequest."Request Status Date Time" := CurrentDateTime;
        TicketRequest."Created Date Time" := CurrentDateTime();
        TicketRequest."Ext. Line Reference No." := EcommSalesLine."Line No.";
        TicketRequest."Item No." := ItemNoCode;
        TicketRequest."Variant Code" := EcommSalesLine."Variant Code";
        TicketRequest."External Item Code" := TicketRequestManager.GetExternalNo(TicketRequest."Item No.", TicketRequest."Variant Code");
        TicketRequest.Quantity := EcommSalesLine.Quantity;
        TicketRequest."Admission Code" := TicketManager.GetDefaultAdmissionCode(ItemNoCode, EcommSalesLine."Variant Code");
#pragma warning disable AA0139, AL0432
        TicketRequest.TicketHolderName := CopyStr(EcomSalesHeader."Sell-to Name", 1, 100);
        if EcomSalesHeader."Language Code" <> '' then
            TicketRequest.TicketHolderPreferredLanguage := EcomSalesHeader."Language Code";
#pragma warning restore AA0139, AL0432
        TicketBOM.Get(TicketRequest."Item No.", TicketRequest."Variant Code", TicketRequest."Admission Code");
        Admission.Get(TicketRequest."Admission Code");

        TicketRequest.Default := TicketBOM.Default;
        TicketRequest."Admission Inclusion" := TicketBOM."Admission Inclusion"::REQUIRED;
        TicketRequest."Admission Description" := Admission.Description;
        TicketRequest."Primary Request Line" := true;
        TicketRequest.Insert();
        PrimarySystemId := TicketRequest.SystemId;
    end;

    internal procedure GenerateToken(TargetField: Text) token: text
    begin
        Token := CopyStr(UpperCase(DelChr(Format(CreateGuid()), '=', '{}-')), 1, MaxStrLen(TargetField));
    end;

    internal procedure ValidateAndUpdateRequestsWithEcommerceDocNo(EcommSalesHeader: Record "NPR Ecom Sales Header")
    begin
        ValidateTicketRequest(EcommSalesHeader);
        UpdateExpiryTimeBasedOnCapturedStatus(EcommSalesHeader);
    end;

    internal procedure ValidateTicketRequest(EcommSalesHeader: Record "NPR Ecom Sales Header")
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        InvalidTicketErr: Label 'No valid ticket reservations found for the provided Token.';
    begin
        TicketRequest.SetCurrentKey("Session Token ID");
        TicketRequest.SetFilter("Session Token ID", '=%1', EcommSalesHeader."Ticket Reservation Token");
        if not TicketRequest.FindFirst() then
            Error(InvalidTicketErr);

        TicketRequest.Reset();
        TicketRequest.SetFilter("Session Token ID", '=%1', EcommSalesHeader."Ticket Reservation Token");
        TicketRequest.SetFilter("Request Status", '<>%1', TicketRequest."Request Status"::REGISTERED);
        if TicketRequest.FindSet() then
            repeat
                if (TicketRequest."Request Status" <> TicketRequest."Request Status"::Confirmed) or
                   (TicketRequest."External Order No." <> EcommSalesHeader."External No.")
                then
                    Error(InvalidTicketErr);
            until TicketRequest.Next() = 0;
    end;

    internal procedure UpdateExpiryTimeBasedOnCapturedStatus(var EcommSalesHeader: Record "NPR Ecom Sales Header")
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        AllCaptured: Boolean;
        NewExpiryDateTime: DateTime;
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcommSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Ticket);
        EcomSalesLine.SetFilter(Quantity, '<>0');
        if not EcomSalesLine.IsEmpty() then begin
            EcomSalesLine.SetLoadFields(Captured);
            EcomSalesLine.SetRange(Captured, false);
            AllCaptured := EcomSalesLine.IsEmpty();
        end;
        NewExpiryDateTime := CalcNewExpiryDate(AllCaptured);

        TicketRequest.SetCurrentKey("Session Token ID");
        TicketRequest.SetLoadFields("Ecom Sales Id", "Expires Date Time", "Session Token ID", "Request Status");
        TicketRequest.SetFilter("Session Token ID", '=%1', EcommSalesHeader."Ticket Reservation Token");
        TicketRequest.SetFilter("Request Status", '=%1', TicketRequest."Request Status"::REGISTERED);
        if TicketRequest.FindSet() then
            repeat
                if TicketRequest."Ecom Sales Id" <> EcommSalesHeader.SystemId then
                    TicketRequest."Ecom Sales Id" := EcommSalesHeader.SystemId;
                TicketRequest."Expires Date Time" := NewExpiryDateTime;
                TicketRequest.Modify();
            until TicketRequest.Next() = 0;
    end;

    local procedure CalcNewExpiryDate(AllCaptured: Boolean) NewExpiryDateTime: DateTime
    begin
        if AllCaptured then
            NewExpiryDateTime := CreateDateTime(CalcDate('<+10Y>', DT2Date(CurrentDateTime())), DT2Time(CurrentDateTime()))
        else
            NewExpiryDateTime := CreateDateTime(CalcDate('<+30D>', DT2Date(CurrentDateTime())), DT2Time(CurrentDateTime()));
    end;

    local procedure UpdateTicketReservationAfterFinalize(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        ScheduleEntry: Record "NPR TM Admis. Schedule Entry";
        IssuedScheduleEntryNo: Integer;
    begin
        TicketRequest.Reset();
        TicketRequest.ReadIsolation := TicketRequest.ReadIsolation::UpdLock;
        TicketRequest.SetCurrentKey("Session Token ID");
        TicketRequest.SetLoadFields("Admission Created", "External Adm. Sch. Entry No.", "Admission Code", "Scheduled Time Description", "Ext. Line Reference No.");
        TicketRequest.SetFilter("Session Token ID", '=%1', EcomSalesHeader."Ticket Reservation Token");
        TicketRequest.FindSet();
        repeat
            if (TicketRequest."Admission Created") then begin
                IssuedScheduleEntryNo := GetIssuedScheduleEntryNo(EcomSalesHeader."Ticket Reservation Token", TicketRequest);
                if (IssuedScheduleEntryNo <> 0) then
                    TicketRequest."External Adm. Sch. Entry No." := IssuedScheduleEntryNo;

                if (TicketRequest."External Adm. Sch. Entry No." > 0) then begin
                    ScheduleEntry.SetLoadFields("Admission Start Date", "Admission Start Time");
                    ScheduleEntry.SetFilter("External Schedule Entry No.", '=%1', TicketRequest."External Adm. Sch. Entry No.");
                    ScheduleEntry.SetFilter(Cancelled, '=%1', false);
                    if (ScheduleEntry.FindFirst()) then
                        TicketRequest."Scheduled Time Description" := StrSubstNo('%1 - %2', ScheduleEntry."Admission Start Date", ScheduleEntry."Admission Start Time");
                end;
                TicketRequest.Modify();
            end;

        until (TicketRequest.Next() = 0);
    end;

    local procedure GetIssuedScheduleEntryNo(Token: Text[100]; TicketRequest: Record "NPR TM Ticket Reservation Req."): Integer
    var
        TicketResponse: Record "NPR TM Ticket Reserv. Resp.";
        Ticket: Record "NPR TM Ticket";
        AccessEntry: Record "NPR TM Ticket Access Entry";
        DetailedEntry: Record "NPR TM Det. Ticket AccessEntry";
    begin
        TicketResponse.SetCurrentKey("Session Token ID");
        TicketResponse.SetLoadFields("Request Entry No.");
        TicketResponse.SetFilter("Session Token ID", '=%1', Token);
        TicketResponse.SetFilter("Ext. Line Reference No.", '=%1', TicketRequest."Ext. Line Reference No.");
        if (not TicketResponse.FindFirst()) then
            exit(0);

        Ticket.SetFilter("Ticket Reservation Entry No.", '=%1', TicketResponse."Request Entry No.");
        if (not Ticket.FindFirst()) then
            exit(0);

        AccessEntry.SetFilter("Ticket No.", '=%1', Ticket."No.");
        AccessEntry.SetFilter("Admission Code", '=%1', TicketRequest."Admission Code");
        if (not AccessEntry.FindFirst()) then
            exit(0);

        DetailedEntry.SetCurrentKey("Ticket Access Entry No.");
        DetailedEntry.SetLoadFields("External Adm. Sch. Entry No.");
        DetailedEntry.SetFilter("Ticket Access Entry No.", '=%1', AccessEntry."Entry No.");
        DetailedEntry.SetFilter(Quantity, '>%1', 0);
        DetailedEntry.SetFilter(Type, '=%1', DetailedEntry.Type::RESERVATION);
        if (not DetailedEntry.FindLast()) then
            DetailedEntry.SetFilter(Type, '=%1', DetailedEntry.Type::INITIAL_ENTRY);
        if (not DetailedEntry.FindLast()) then
            exit(0);
        exit(DetailedEntry."External Adm. Sch. Entry No.");
    end;

    internal procedure BuildTicketTempBufferForDoc(EcomSalesHeader: Record "NPR Ecom Sales Header"; var TempTicket: Record "NPR TM Ticket" temporary)
    var
        TicketReservReq: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
    begin
        if EcomSalesHeader."Ticket Reservation Token" = '' then
            exit;
        TicketReservReq.SetCurrentKey("Session Token ID");
        TicketReservReq.SetRange("Session Token ID", EcomSalesHeader."Ticket Reservation Token");
        if not TicketReservReq.FindSet() then
            exit;
        repeat
            Ticket.SetCurrentKey("Ticket Reservation Entry No.");
            Ticket.SetRange("Ticket Reservation Entry No.", TicketReservReq."Entry No.");
            if Ticket.FindSet() then
                repeat
                    TempTicket := Ticket;
                    TempTicket.SystemId := Ticket.SystemId;
                    if TempTicket.Insert(false, true) then;
                until Ticket.Next() = 0;
        until TicketReservReq.Next() = 0;
    end;

    internal procedure BuildTicketTempBufferForLine(EcomSalesLine: Record "NPR Ecom Sales Line"; var TempTicket: Record "NPR TM Ticket" temporary)
    var
        TicketReservReq: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
    begin
        if IsNullGuid(EcomSalesLine."Ticket Reservation Line Id") then
            exit;
        if not TicketReservReq.GetBySystemId(EcomSalesLine."Ticket Reservation Line Id") then
            exit;
        Ticket.SetCurrentKey("Ticket Reservation Entry No.");
        Ticket.SetRange("Ticket Reservation Entry No.", TicketReservReq."Entry No.");
        if Ticket.FindSet() then
            repeat
                TempTicket := Ticket;
                TempTicket.SystemId := Ticket.SystemId;
                if TempTicket.Insert(false, true) then;
            until Ticket.Next() = 0;
    end;

    internal procedure OpenTicketCardForSystemId(SystemIdParam: Guid)
    var
        Ticket: Record "NPR TM Ticket";
        NotAvailableMsg: Label 'This ticket is no longer available in the system.';
    begin
        if not Ticket.GetBySystemId(SystemIdParam) then begin
            Message(NotAvailableMsg);
            exit;
        end;
        Ticket.SetRecFilter();
        Page.Run(Page::"NPR TM Ticket Card", Ticket);
    end;

    internal procedure ShowRelatedTicketsAction(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        TempTicket: Record "NPR TM Ticket" temporary;
    begin
        BuildTicketTempBufferForDoc(EcomSalesHeader, TempTicket);
        if not TempTicket.IsEmpty() then
            Page.RunModal(Page::"NPR TM Ticket List", TempTicket);
    end;

    internal procedure ShowRelatedTicketsAction(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        TempTicket: Record "NPR TM Ticket" temporary;
        NoTicketFoundMsg: Label 'No tickets are linked to this line.';
    begin
        BuildTicketTempBufferForLine(EcomSalesLine, TempTicket);
        case TempTicket.Count() of
            0:
                Message(NoTicketFoundMsg);
            1:
                begin
                    TempTicket.FindFirst();
                    OpenTicketCardForSystemId(TempTicket.SystemId);
                end;
            else
                Page.RunModal(Page::"NPR TM Ticket List", TempTicket);
        end;
    end;

    internal procedure ValidTicketRequest(var EcommSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        Admission: Record "NPR TM Admission";
        TicketBOM: Record "NPR TM Ticket Admission BOM";
        AdmissionCode: Code[20];
    begin
        AdmissionCode := GetAdmissionCode(EcommSalesLine);
        GetAdmissionOrError(AdmissionCode, Admission);
        ValidateSupportedDefaultSchedule(Admission);
        ValidateCapacityRules(Admission);
        ValidateScheduleAvailability(Admission, AdmissionCode);
        ValidateNoDependencyRules(Admission, AdmissionCode);
        GetTicketBomOrError(EcommSalesLine, AdmissionCode, TicketBOM);
        ValidateBomRules(TicketBOM, EcommSalesLine, AdmissionCode);
        exit(true);
    end;

    local procedure GetAdmissionCode(EcommSalesLine: Record "NPR Ecom Sales Line") AdmissionCode: Code[20]
    var
        ItemNoCode: Code[20];
    begin
        Evaluate(ItemNoCode, EcommSalesLine."No.");
        AdmissionCode := TicketManager.GetDefaultAdmissionCode(ItemNoCode, EcommSalesLine."Variant Code");
    end;

    local procedure GetAdmissionOrError(AdmissionCode: Code[20]; var Admission: Record "NPR TM Admission")
    var
        InvalidAdmissionCode: Label 'Admission Code [%1] is not a valid admission code.';
    begin
        if not Admission.Get(AdmissionCode) then
            Error(InvalidAdmissionCode, AdmissionCode);
    end;

    local procedure ValidateSupportedDefaultSchedule(Admission: Record "NPR TM Admission")
    var
        AdmissionCodeErr: Label 'Ticket with Admission Code %1 cannot be created from this flow because its Default Schedule is not supported. Please use the Ticket APIs for other scheduling options.';
    begin
        if (Admission."Default Schedule" <> Admission."Default Schedule"::NEXT_AVAILABLE) and
        (Admission."Default Schedule" <> Admission."Default Schedule"::NONE) and
        (Admission."Default Schedule" <> Admission."Default Schedule"::TODAY) then
            Error(AdmissionCodeErr, Admission."Admission Code");
    end;

    local procedure ValidateCapacityRules(Admission: Record "NPR TM Admission")
    var
        CapacityControlErr: Label 'Only ticket without Capacity control can be created from here. Please use the Ticket APIs for other options.', Locked = true;
        CapacityLimitErr: Label 'Only ticket with %1 Capacity Limits can be created from here. Please use the Ticket APIs for other options.', Locked = true;
    begin
        if Admission."Capacity Control" <> Admission."Capacity Control"::NONE then
            Error(CapacityControlErr);
        if Admission."Capacity Limits By" <> Admission."Capacity Limits By"::Override then
            Error(CapacityLimitErr, Admission."Capacity Limits By"::Override);
    end;

    local procedure ValidateScheduleAvailability(Admission: Record "NPR TM Admission"; AdmissionCode: Code[20])
    var
        NoOpenScheduleErr: Label 'Admission %1 has no open schedule entry for today.';
        NoAvailableScheduleErr: Label 'Admission %1 has no open schedule entry available.';
    begin
        if Admission."Default Schedule" = Admission."Default Schedule"::TODAY then
            if not CheckOpenScheduleEntryWithStartDate(AdmissionCode) then
                Error(NoOpenScheduleErr, AdmissionCode);
        if Admission."Default Schedule" = Admission."Default Schedule"::NEXT_AVAILABLE then
            if not CheckAnyOpenScheduleEntry(AdmissionCode) then
                Error(NoAvailableScheduleErr, AdmissionCode);
    end;

    local procedure ValidateNoDependencyRules(Admission: Record "NPR TM Admission"; AdmissionCode: Code[20])
    var
        DependencyErr: Label 'Admission %1 has dependency rules which are not supported for ecommerce tickets.', Locked = true;
    begin
        if Admission."Dependency Code" <> '' then
            Error(DependencyErr, AdmissionCode);
    end;

    local procedure GetTicketBomOrError(EcommSalesLine: Record "NPR Ecom Sales Line"; AdmissionCode: Code[20]; var TicketBOM: Record "NPR TM Ticket Admission BOM")
    var
        NoBomEntryErr: Label 'Admission Code %1 is not configured for item %2.';
    begin
#pragma warning disable AA0139
        if not TicketBOM.Get(EcommSalesLine."No.", EcommSalesLine."Variant Code", AdmissionCode) then
            Error(NoBomEntryErr, AdmissionCode, EcommSalesLine."No.");
#pragma warning restore AA0139
    end;

    local procedure ValidateBomRules(TicketBOM: Record "NPR TM Ticket Admission BOM"; EcommSalesLine: Record "NPR Ecom Sales Line"; AdmissionCode: Code[20])
    var
        AdmissionInclusionErr: Label 'Admission %1 is optional and cannot be used in the ecommerce direct flow. Use the Ticket Reservation APIs instead.', Locked = true;
        ActivationMethodErr: Label 'Admission %1 has activation method %2 which is not supported for ecommerce tickets.', Locked = true;
    begin
        if TicketBOM."Admission Inclusion" <> TicketBOM."Admission Inclusion"::REQUIRED then
            Error(AdmissionInclusionErr, AdmissionCode);

        if TicketBOM."Activation Method" = TicketBOM."Activation Method"::POS then
            Error(ActivationMethodErr, AdmissionCode, TicketBOM."Activation Method");

        if TicketBOM."Activation Method" = TicketBOM."Activation Method"::NA then
            ValidateTicketTypeActivationMethod(EcommSalesLine."No.", AdmissionCode);
    end;

    local procedure CheckOpenScheduleEntryWithStartDate(AdmissionCode: Code[20]): Boolean
    begin
        exit(CheckOpenScheduleEntry(AdmissionCode, true));
    end;

    local procedure CheckAnyOpenScheduleEntry(AdmissionCode: Code[20]): Boolean
    begin
        exit(CheckOpenScheduleEntry(AdmissionCode, false));
    end;

    local procedure CheckOpenScheduleEntry(AdmissionCode: Code[20]; CheckStartDate: Boolean): Boolean
    var
        ScheduleEntry: Record "NPR TM Admis. Schedule Entry";
        TicketManagement: Codeunit "NPR TM Ticket Management";
        TicketTimeHelper: Codeunit "NPR TM TimeHelper";
        LocalDateTime: DateTime;
        LocalDate: Date;
        LocalTime: Time;
        ResponseMessage: Text;
        ResponseCode: Integer;
    begin
        LocalDateTime := TicketTimeHelper.GetLocalTimeAtAdmission(AdmissionCode);
        LocalDate := DT2Date(LocalDateTime);
        LocalTime := DT2Time(LocalDateTime);

        ScheduleEntry.SetRange("Admission Code", AdmissionCode);
        ScheduleEntry.SetRange(Cancelled, false);
        ScheduleEntry.SetRange("Admission Is", ScheduleEntry."Admission Is"::OPEN);

        if CheckStartDate then
            ScheduleEntry.SetFilter("Admission Start Date", '<=%1', LocalDate);
        ScheduleEntry.SetFilter("Admission End Date", '>=%1', LocalDate);
        if not ScheduleEntry.FindSet() then
            exit(false);
        repeat
            if not TicketManagement.IsSelectedAdmissionSchEntryExpired(ScheduleEntry, LocalDate, LocalTime, ResponseMessage, ResponseCode) then
                exit(true);
        until ScheduleEntry.Next() = 0;

        exit(false);
    end;

    local procedure ValidateTicketTypeActivationMethod(ItemNo: Text[50]; AdmissionCode: Code[20])
    var
        Item: Record Item;
        TicketType: Record "NPR TM Ticket Type";
        ItemNoCode: Code[20];
        TicketTypeActivationMethodErr: Label 'Admission %1 cannot be used for ecommerce tickets because ticket type %2 uses a POS-only activation method.', locked = true;
    begin
        Evaluate(ItemNoCode, ItemNo);
        Item.SetLoadFields("NPR Ticket Type");
        if not Item.Get(ItemNoCode) then
            exit;
        if Item."NPR Ticket Type" = '' then
            exit;
        if not TicketType.Get(Item."NPR Ticket Type") then
            exit;
        if TicketType."Activation Method" in [TicketType."Activation Method"::POS_DEFAULT, TicketType."Activation Method"::POS_ALL] then
            Error(TicketTypeActivationMethodErr, AdmissionCode, Item."NPR Ticket Type");
    end;

    local procedure SetTicketLinesToProcessFilters(var EcomSalesLine: Record "NPR Ecom Sales Line"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Ticket);
        EcomSalesLine.SetFilter("Virtual Item Process Status", '<>%1', EcomSalesLine."Virtual Item Process Status"::Processed);
        EcomSalesLine.SetRange(Captured, true);
        EcomSalesLine.SetFilter(Quantity, '<>0');
    end;

    internal procedure ConfirmTickets(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesHeader2: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        ConfirmedWithDifDoc: Boolean;
        MissingtokenErr: Label 'Processing Token must be set before confirming tickets.';
        MissingReservationErr: Label 'No ticket reservations found for the provided Token or it was already confirmed with another document.';
        MismatchedErr: Label 'Ticket reservations were already confirmed with another Ecommerce order.';
        ReservationLineNotInTokenErr: Label 'Ticket line %1 cannot be processed because %2 %3 does not exist or does not belong to %4 %5.', Comment = '%1 - line no., %2 - reservation line id field caption, %3 - reservation line id, %4 - token field caption, %5 - token';
    begin
        EcomSalesHeader2.Get(EcomSalesHeader.RecordId);

        if EcomSalesHeader2."Ticket Reservation Token" = '' then
            Error(MissingtokenErr);
        if not TicketRequestExists(EcomSalesHeader2, 0) then
            Error(MissingReservationErr);
        if AlreadyConfirmed(EcomSalesHeader2, ConfirmedWithDifDoc) then begin
            if ConfirmedWithDifDoc then
                Error(MismatchedErr);
            exit;
        end;
        // Runs before the first write, so a refused document confirms none of its tickets.
        CheckIssuedTicketsUsable(EcomSalesHeader2);
#pragma warning disable AA0139, AL0432
        TicketRequestManager.SetReservationRequestExtraInfo(EcomSalesHeader2."Ticket Reservation Token", EcomSalesHeader2."Sell-to Email", EcomSalesHeader2."External No.", CopyStr(EcomSalesHeader2."Sell-to Name", 1, 100), EcomSalesHeader2."Language Code");
#pragma warning restore AA0139, AL0432
        SetTicketLinesToProcessFilters(EcomSalesLine, EcomSalesHeader2);
        if not EcomSalesLine.FindSet() then
            exit;
        repeat
            if not IsTicketReservationLineInToken(EcomSalesLine."Ticket Reservation Line Id", EcomSalesHeader2."Ticket Reservation Token") then
                Error(ReservationLineNotInTokenErr, EcomSalesLine."Line No.", EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), EcomSalesLine."Ticket Reservation Line Id", EcomSalesHeader2.FieldCaption("Ticket Reservation Token"), EcomSalesHeader2."Ticket Reservation Token");
            TicketRequest.GetBySystemId(EcomSalesLine."Ticket Reservation Line Id");
            TicketRequestManager.ConfirmReservationRequestWithValidate(EcomSalesHeader2."Ticket Reservation Token", TicketRequest."Ext. Line Reference No.");
            UpdateTicketOnConfirm(EcomSalesHeader2, EcomSalesLine, TicketRequest);
        until EcomSalesLine.Next() = 0;
    end;

    local procedure CheckIssuedTicketsUsable(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
        GroupRequest: Record "NPR TM Ticket Reservation Req.";
        Ticket: Record "NPR TM Ticket";
        Admission: Record "NPR TM Admission";
        ScheduleEntry: Record "NPR TM Admis. Schedule Entry";
        TicketTimeHelper: Codeunit "NPR TM TimeHelper";
        LocalNow: DateTime;
        ExtScheduleEntryNo: Integer;
        ResponseCode: Integer;
        ResponseMessage: Text;
        SlotPassedErr: Label 'Tickets for %1 %2 cannot be confirmed. %3', Comment = '%1 = Line No. field caption, %2 = ecommerce line no., %3 = reason the time slot can no longer be used';
        SlotCancelledErr: Label 'Tickets for %1 %2 cannot be confirmed. The reserved %3 (%4) for %5 ''%6'' is cancelled, closed or no longer exists.', Comment = '%1 = Line No. field caption, %2 = ecommerce line no., %3 = External Schedule Entry No. field caption, %4 = external schedule entry no., %5 = Admission Code field caption, %6 = admission code';
        TicketExpiredErr: Label 'Tickets for %1 %2 cannot be confirmed. Ticket %3 expired on %4.', Comment = '%1 = Line No. field caption, %2 = ecommerce line no., %3 = external ticket no., %4 = ticket valid to date';
    begin
        SetTicketLinesToProcessFilters(EcomSalesLine, EcomSalesHeader);
        if not EcomSalesLine.FindSet() then
            exit;

        TicketRequest.SetLoadFields("Ext. Line Reference No.");
        GroupRequest.SetCurrentKey("Session Token ID", "Ext. Line Reference No.");
        GroupRequest.SetLoadFields("Ext. Line Reference No.", "Admission Code", "External Adm. Sch. Entry No.");
        GroupRequest.SetRange("Session Token ID", EcomSalesHeader."Ticket Reservation Token");
        Ticket.SetCurrentKey("Ticket Reservation Entry No.");
        Ticket.SetLoadFields("External Ticket No.", "Valid To Date");
        Ticket.SetFilter("Valid To Date", '<%1', DT2Date(CurrentDateTime()));
        Admission.SetLoadFields("Prebook Is Required");
        ScheduleEntry.SetCurrentKey("External Schedule Entry No.");
        ScheduleEntry.SetLoadFields("Admission Code", "Admission Start Date", "Admission Start Time", "Admission End Date", "Admission End Time", "Event Arrival Until Time");
        ScheduleEntry.SetRange(Cancelled, false);
        ScheduleEntry.SetRange("Admission Is", ScheduleEntry."Admission Is"::OPEN);
        repeat
            CheckTicketReservationLineForValidation(EcomSalesHeader, EcomSalesLine);
            if not IsNullGuid(EcomSalesLine."Ticket Reservation Line Id") then
                if TicketRequest.GetBySystemId(EcomSalesLine."Ticket Reservation Line Id") then begin
                    GroupRequest.SetRange("Ext. Line Reference No.", TicketRequest."Ext. Line Reference No.");
                    GroupRequest.SetRange("Admission Created");
                    GroupRequest.SetRange("Primary Request Line", true);
                    if GroupRequest.FindSet() then
                        repeat
                            Ticket.SetRange("Ticket Reservation Entry No.", GroupRequest."Entry No.");
                            if Ticket.FindFirst() then
                                Error(TicketExpiredErr, EcomSalesLine.FieldCaption("Line No."), EcomSalesLine."Line No.", Ticket."External Ticket No.", Ticket."Valid To Date");
                        until GroupRequest.Next() = 0;

                    GroupRequest.SetRange("Primary Request Line");
                    GroupRequest.SetRange("Admission Created", true);
                    if GroupRequest.FindSet() then
                        repeat
                            // Only prebook admissions hold the ticket to its slot. The gate admits other tickets into the slot open at scan time.
                            if Admission.Get(GroupRequest."Admission Code") then
                                if Admission."Prebook Is Required" then begin
                                    ExtScheduleEntryNo := GetIssuedScheduleEntryNo(EcomSalesHeader."Ticket Reservation Token", GroupRequest);
                                    if ExtScheduleEntryNo <= 0 then
                                        ExtScheduleEntryNo := GroupRequest."External Adm. Sch. Entry No.";
                                    if ExtScheduleEntryNo > 0 then begin
                                        ScheduleEntry.SetRange("External Schedule Entry No.", ExtScheduleEntryNo);
                                        ScheduleEntry.SetRange("Admission Code", GroupRequest."Admission Code");
                                        if not ScheduleEntry.FindFirst() then
                                            Error(SlotCancelledErr, EcomSalesLine.FieldCaption("Line No."), EcomSalesLine."Line No.", ScheduleEntry.FieldCaption("External Schedule Entry No."), ExtScheduleEntryNo, ScheduleEntry.FieldCaption("Admission Code"), GroupRequest."Admission Code");
                                        LocalNow := TicketTimeHelper.GetLocalTimeAtAdmission(GroupRequest."Admission Code");
                                        if TicketManager.IsSelectedAdmissionSchEntryExpired(ScheduleEntry, DT2Date(LocalNow), DT2Time(LocalNow), ResponseMessage, ResponseCode) then
                                            Error(SlotPassedErr, EcomSalesLine.FieldCaption("Line No."), EcomSalesLine."Line No.", ResponseMessage);
                                    end;
                                end;
                        until GroupRequest.Next() = 0;
                end;
        until EcomSalesLine.Next() = 0;
    end;

    internal procedure IsTicketReservationLineInToken(ReservationLineId: Guid; Token: Text[100]): Boolean
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
    begin
        TicketRequest.SetLoadFields("Session Token ID");
        if not TicketRequest.GetBySystemId(ReservationLineId) then
            exit(false);
        exit(TicketRequest."Session Token ID" = Token);
    end;

    internal procedure CheckTicketReservationLineForValidation(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        ConfirmedWithDifDoc: Boolean;
        ReservationLineNotInTokenErr: Label 'Ticket line %1 cannot be processed because %2 %3 does not exist or does not belong to %4 %5.', Comment = '%1 - line no., %2 - reservation line id field caption, %3 - reservation line id, %4 - token field caption, %5 - token';
    begin
        if EcomSalesLine."Virtual Item Process Status" = EcomSalesLine."Virtual Item Process Status"::Processed then
            exit;
        if AlreadyConfirmed(EcomSalesHeader, ConfirmedWithDifDoc) then
            exit;
        if not IsTicketReservationLineInToken(EcomSalesLine."Ticket Reservation Line Id", EcomSalesHeader."Ticket Reservation Token") then
            Error(ReservationLineNotInTokenErr, EcomSalesLine."Line No.", EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), EcomSalesLine."Ticket Reservation Line Id", EcomSalesHeader.FieldCaption("Ticket Reservation Token"), EcomSalesHeader."Ticket Reservation Token");
    end;

    local procedure UpdateTicketOnConfirm(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; TicketRequest: Record "NPR TM Ticket Reservation Req.")
    var
        Ticket: Record "NPR TM Ticket";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        WholeAmountExclVat: Decimal;
        WholeAmountInclVat: Decimal;
        RemainingExclVat: Decimal;
        RemainingInclVat: Decimal;
        PerTicketExclVat: Decimal;
        PerTicketInclVat: Decimal;
        LCYPrecision: Decimal;
        TicketCount: Integer;
        Index: Integer;
    begin
        // Convert the whole line once, then allocate it across the tickets with the rounding remainder placed on the last ticket,
        // so the per-ticket amounts re-sum exactly to the converted line total (converting per-unit and multiplying can drift).
        CalculateTicketLineAmounts(EcomSalesHeader, EcomSalesLine, WholeAmountExclVat, WholeAmountInclVat);

        Ticket.Reset();
        Ticket.SetRange("Ticket Reservation Entry No.", TicketRequest."Entry No.");
        TicketCount := Ticket.Count();
        if TicketCount = 0 then
            exit;

        LCYPrecision := EcomSalesDocUtils.LCYAmountRoundingPrecision();
        PerTicketExclVat := Round(WholeAmountExclVat / TicketCount, LCYPrecision);
        PerTicketInclVat := Round(WholeAmountInclVat / TicketCount, LCYPrecision);
        RemainingExclVat := WholeAmountExclVat;
        RemainingInclVat := WholeAmountInclVat;

        Ticket.SetLoadFields(AmountExclVat, AmountInclVat, "Sales Header No.");
        if Ticket.FindSet(true) then
            repeat
                Index += 1;
                if Ticket."Sales Header No." = '' then
                    Ticket."Sales Header No." := TicketRequest."External Order No.";
                if Index = TicketCount then begin
                    Ticket.AmountExclVat := RemainingExclVat;
                    Ticket.AmountInclVat := RemainingInclVat;
                end else begin
                    Ticket.AmountExclVat := PerTicketExclVat;
                    Ticket.AmountInclVat := PerTicketInclVat;
                    RemainingExclVat -= PerTicketExclVat;
                    RemainingInclVat -= PerTicketInclVat;
                end;
                Ticket.Modify();
            until Ticket.Next() = 0;
    end;

    local procedure CalculateTicketLineAmounts(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; var AmountExclVat: Decimal; var AmountInclVat: Decimal)
    var
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        LineAmountLCY: Decimal;
        LCYPrecision: Decimal;
    begin
        AmountExclVat := 0;
        AmountInclVat := 0;

        LineAmountLCY := EcomVirtualItemMgt.ConvertLineAmountToLCY(EcomSalesHeader, EcomSalesLine."Line Amount");
        LCYPrecision := EcomSalesDocUtils.LCYAmountRoundingPrecision(); // Amounts are LCY here, so split VAT at LCY precision, not a hardcoded 0.01.
        if EcomSalesHeader."Price Excl. VAT" then begin
            AmountExclVat := LineAmountLCY;
            AmountInclVat := Round(LineAmountLCY * (1 + EcomSalesLine."VAT %" / 100), LCYPrecision);
        end else begin
            AmountInclVat := LineAmountLCY;
            AmountExclVat := Round(LineAmountLCY / (1 + EcomSalesLine."VAT %" / 100), LCYPrecision);
        end;
    end;

    local procedure AlreadyConfirmed(EcomSalesHeader: Record "NPR Ecom Sales Header"; var RaiseError: Boolean): Boolean
    var
        TicketRequest: Record "NPR TM Ticket Reservation Req.";
    begin
        TicketRequest.SetCurrentKey("Session Token ID");
        TicketRequest.SetFilter("Session Token ID", '=%1', EcomSalesHeader."Ticket Reservation Token");
        TicketRequest.SetFilter("Request Status", '=%1', TicketRequest."Request Status"::Confirmed);

        If not TicketRequest.FindFirst() then
            exit(false);

        RaiseError := TicketRequest."External Order No." <> EcomSalesHeader."External No.";
        exit(true);
    end;

    internal procedure ChangeEcommerceTicketReservationToken(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        TicketReservationRemap: Page "NPR Ticket Reservation Remap";
        TempRemapBuffer: Record "NPR Ticket Reservation Buffer" temporary;
        ConfirmManagement: Codeunit "Confirm Management";
        ConfirmMsg: Label 'This action will allow assigning a registered Ticket reservation token to this ecommerce document.\Do you want to continue?';
        NoSelectionErr: Label 'No reservation token was selected.';
        SuccessMsg: Label 'Ticket reservation token %1 has been successfully assigned to this document.', Comment = '%1=Session Token ID';
        NewReservationToken: Text[100];
    begin
        if (not EcomSalesHeader."Tickets Exist") then
            exit;
        if not ConfirmManagement.GetResponseOrDefault(ConfirmMsg, true) then
            exit;
        TicketReservationRemap.LookupMode(true);
        TicketReservationRemap.SetDocument(EcomSalesHeader);
        if TicketReservationRemap.RunModal() <> Action::LookupOK then
            exit;

        if not TicketReservationRemap.GetApplyConfirmed() then
            exit;

        NewReservationToken := TicketReservationRemap.GetNewReservationToken();
        if NewReservationToken = '' then
            Error(NoSelectionErr);

        TicketReservationRemap.GetLineMappings(TempRemapBuffer);
        ApplyTicketReservationRemap(EcomSalesHeader, NewReservationToken, TempRemapBuffer);

        Message(SuccessMsg, NewReservationToken);
    end;

    internal procedure ApplyTicketReservationRemap(var EcomSalesHeader: Record "NPR Ecom Sales Header"; NewReservationToken: Text[100]; var TempRemapBuffer: Record "NPR Ticket Reservation Buffer" temporary)
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomCreateTicketProcess: Codeunit "NPR EcomCreateTicketProcess";
        RemapLineNotInTokenErr: Label 'Ticket line %1 cannot be mapped because %2 %3 does not belong to the new %4 %5.', Comment = '%1 - line no., %2 - reservation line id field caption, %3 - reservation line id, %4 - token field caption, %5 - new token';
    begin
        if TempRemapBuffer.FindSet() then
            repeat
                if not IsTicketReservationLineInToken(TempRemapBuffer."Ticket Reservation Line Id", NewReservationToken) then
                    Error(RemapLineNotInTokenErr, TempRemapBuffer."Sales Line No.", EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), TempRemapBuffer."Ticket Reservation Line Id", EcomSalesHeader.FieldCaption("Ticket Reservation Token"), NewReservationToken);
            until TempRemapBuffer.Next() = 0;

        if TempRemapBuffer.FindSet() then
            repeat
                EcomSalesLine.Reset();
                EcomSalesLine.SetRange("Document Entry No.", TempRemapBuffer."Document Entry No.");
                EcomSalesLine.SetRange("Line No.", TempRemapBuffer."Sales Line No.");
                EcomSalesLine.FindFirst();
                EcomSalesLine."Ticket Reservation Line Id" := TempRemapBuffer."Ticket Reservation Line Id";
                EcomSalesLine.Modify(true);
            until TempRemapBuffer.Next() = 0;

        EcomSalesHeader."Ticket Reservation Token" := NewReservationToken;
        EcomSalesHeader."Ticket Processing Status" := EcomSalesHeader."Ticket Processing Status"::Pending;
        EcomSalesHeader."Ticket Retry Count" := 0;
        EcomCreateTicketProcess.UpdateVirtualItemDocStatus(EcomSalesHeader);
        ClearVirtualItemErrorMessagesOnLines(EcomSalesHeader);
        EcomSalesHeader.Modify(true);
        UpdateExpiryTimeBasedOnCapturedStatus(EcomSalesHeader);
    end;

    local procedure ClearVirtualItemErrorMessagesOnLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Ticket);
        EcomSalesLine.ModifyAll("Virtual Item Process ErrMsg", '');
        EcomSalesLine.ModifyAll("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::" ");
    end;

    var
        TicketRequestManager: Codeunit "NPR TM Ticket Request Manager";
        TicketManager: Codeunit "NPR TM Ticket Management";
}
#endif
