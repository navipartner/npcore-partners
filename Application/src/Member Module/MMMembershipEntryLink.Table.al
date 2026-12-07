table 6151243 "NPR MM Membership Entry Link"
{
    Access = Internal;
    Caption = 'MM Membership Entry Link';
    DataClassification = CustomerContent;

    fields
    {
        field(1; "Entry No."; Integer)
        {
            AutoIncrement = true;
            Caption = 'Entry No.';
            DataClassification = CustomerContent;
        }
        field(10; "Membership Entry No."; Integer)
        {
            Caption = 'Membership Ledger Entry No.';
            DataClassification = CustomerContent;
            TableRelation = "NPR MM Membership Entry"."Entry No.";
        }
        field(20; Context; Option)
        {
            Caption = 'Context';
            DataClassification = CustomerContent;
            OptionCaption = 'New,Regret,Renew,Upgrade,Extend,List,Cancel,Auto-Renew,Foreign Membership,Print Card,Print Member,Print Membership';
            OptionMembers = NEW,REGRET,RENEW,UPGRADE,EXTEND,LIST,CANCEL,AUTORENEW,FOREIGN,PRINT_CARD,PRINT_ACCOUNT,PRINT_MEMBERSHIP;
        }
        field(30; "Initial Valid Until Date"; Date)
        {
            Caption = 'Initial Valid Until Date';
            DataClassification = CustomerContent;
            ObsoleteState = Pending;
            ObsoleteTag = '2025-10-06';
            ObsoleteReason = 'Replaced by "Context Period Ending Date"';
        }
        field(40; "New Valid Until Date"; Date)
        {
            Caption = 'New Valid Until Date';
            DataClassification = CustomerContent;
            ObsoleteState = Pending;
            ObsoleteTag = '2025-10-06';
            ObsoleteReason = 'Replaced by "Context Period Starting Date"';
        }
        field(50; "Document Type"; Integer)
        {
            Caption = 'Document Type';
            DataClassification = CustomerContent;
        }
        field(60; "Document No."; Code[20])
        {
            Caption = 'Document No.';
            DataClassification = CustomerContent;
        }
        field(70; "Document Line No."; Integer)
        {
            Caption = 'Document Line No.';
            DataClassification = CustomerContent;
        }
        field(80; "Context Period Starting Date"; Date)
        {
            Caption = 'Context Period Starting Date';
            DataClassification = CustomerContent;
        }
        field(90; "Context Period Ending Date"; Date)
        {
            Caption = 'Context Period Ending Date';
            DataClassification = CustomerContent;
        }
        field(100; "Commitment Period Enforced"; Boolean)
        {
            Caption = 'Commitment Period Enforced';
            DataClassification = CustomerContent;
        }
    }
    keys
    {
        key(Key1; "Entry No.")
        {
        }
        key(Key2; "Document Type", "Document No.", "Document Line No.")
        {
        }
        key(Key3; "Membership Entry No.", Context)
        {
        }
    }

    internal procedure CreateMembershipEntryLink(MembershipEntry: Record "NPR MM Membership Entry"; SubscriptionRequest: Record "NPR MM Subscr. Request"; EndDateNew: Date)
    var
        MemberInfoCapture: Record "NPR MM Member Info Capture";
    begin
        MemberInfoCapture."Receipt No." := Format(SubscriptionRequest."Entry No.");

        case SubscriptionRequest.Type of
            SubscriptionRequest.Type::Renew:
                MemberInfoCapture."Information Context" := MemberInfoCapture."Information Context"::RENEW;
            SubscriptionRequest.Type::Regret:
                MemberInfoCapture."Information Context" := MemberInfoCapture."Information Context"::REGRET;
            SubscriptionRequest.Type::"Partial Regret":
                MemberInfoCapture."Information Context" := MemberInfoCapture."Information Context"::CANCEL;
        end;

        CreateMembershipEntryLink(MembershipEntry, MemberInfoCapture, EndDateNew, Database::"NPR MM Subscr. Request", false);
    end;

    internal procedure CreateMembershipEntryLink(MembershipEntry: Record "NPR MM Membership Entry"; MemberInfoCapture: Record "NPR MM Member Info Capture"; EndDateNew: Date)
    begin
        CreateMembershipEntryLink(MembershipEntry, MemberInfoCapture, EndDateNew, false);
    end;

    internal procedure CreateMembershipEntryLink(MembershipEntry: Record "NPR MM Membership Entry"; MemberInfoCapture: Record "NPR MM Member Info Capture"; EndDateNew: Date; CommitmentPeriodEnforced: Boolean)
    var
        TableNumber: Integer;
    begin
        TableNumber := Database::"NPR POS Entry Sales Line";
        if (MemberInfoCapture."Receipt No." <> '') then begin
            CreateMembershipEntryLink(MembershipEntry, MemberInfoCapture, EndDateNew, TableNumber, CommitmentPeriodEnforced);
            exit;
        end;

        TableNumber := Database::"Sales Cr.Memo Header";
        if (MemberInfoCapture."Document No." <> '') then begin
            MemberInfoCapture."Receipt No." := MemberInfoCapture."Document No."; // Reference to a BC document or external document
            MemberInfoCapture."Line No." := MemberInfoCapture."Document Line No.";
            if (MembershipEntry."Document Type" = MembershipEntry."Document Type"::"0") then
                TableNumber := Database::"NPR MM Member Info Capture"; // No document type set, so assume external document

            CreateMembershipEntryLink(MembershipEntry, MemberInfoCapture, EndDateNew, TableNumber, CommitmentPeriodEnforced);
            exit;
        end;

        // No document info, so create link based on Membership Entry info, so we can always trace back
        TableNumber := Database::"NPR MM Membership Entry";
        MemberInfoCapture."Receipt No." := CopyStr('INT-' + Format(MembershipEntry."Entry No.", 0, 9).PadLeft(10, '0'), 1, MaxStrLen(MemberInfoCapture."Receipt No.")); // Note: "Entry No." max is 2^31-1 = 2147483647
        MemberInfoCapture."Line No." := MemberInfoCapture."Entry No.";
        CreateMembershipEntryLink(MembershipEntry, MemberInfoCapture, EndDateNew, TableNumber, CommitmentPeriodEnforced);
    end;

    local procedure CreateMembershipEntryLink(MembershipEntry: Record "NPR MM Membership Entry"; MemberInfoCapture: Record "NPR MM Member Info Capture"; EndDateNew: Date; DocumentType: Integer; CommitmentPeriodEnforced: Boolean)
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        DocumentNo: Code[20];
        DocumentLineNo: Integer;
    begin
        if not GetDocumentKeys(DocumentNo, DocumentLineNo, MemberInfoCapture) then
            exit;

        MembershipEntryLink.SetCurrentKey("Document Type", "Document No.", "Document Line No.");
        MembershipEntryLink.SetRange("Document Type", DocumentType);
        MembershipEntryLink.SetRange("Document No.", DocumentNo);
        MembershipEntryLink.SetRange("Document Line No.", DocumentLineNo);
        if not MembershipEntryLink.FindFirst() then begin
            MembershipEntryLink.Init();
            MembershipEntryLink."Entry No." := 0;
            MembershipEntryLink."Document Type" := DocumentType;
            MembershipEntryLink."Document No." := DocumentNo;
            MembershipEntryLink."Document Line No." := DocumentLineNo;
            MembershipEntryLink.Insert();
        end;

        MembershipEntryLink."Membership Entry No." := MembershipEntry."Entry No.";
        MembershipEntryLink.Context := MemberInfoCapture."Information Context";
        case MembershipEntryLink.Context of
            MembershipEntryLink.Context::CANCEL:
                begin
                    MembershipEntryLink."Context Period Starting Date" := EndDateNew;
                    MembershipEntryLink."Context Period Ending Date" := MembershipEntry."Valid Until Date";
                    MembershipEntryLink."Commitment Period Enforced" := CommitmentPeriodEnforced;
                end;
            MembershipEntryLink.Context::REGRET:
                SetRegretDeferralPeriodDates(MembershipEntryLink);
        end;
        MembershipEntryLink.Modify();
    end;

    local procedure SetRegretDeferralPeriodDates(var MembershipEntryLink: Record "NPR MM Membership Entry Link")
    var
        MembershipEntry: Record "NPR MM Membership Entry";
        MembershipEntryLink2: Record "NPR MM Membership Entry Link";
    begin
        MembershipEntryLink2.SetCurrentKey("Membership Entry No.", Context);
        MembershipEntryLink2.SetRange("Membership Entry No.", MembershipEntryLink."Membership Entry No.");
        MembershipEntryLink2.SetFilter(Context, '<>%1', MembershipEntryLink2.Context::REGRET);
        MembershipEntryLink2.SetFilter("Entry No.", '<%1', MembershipEntryLink."Entry No.");
        MembershipEntryLink2.SetLoadFields("Context Period Starting Date", "Context Period Ending Date");
        if MembershipEntryLink2.FindLast() then begin
            // We found the latest Cancel
            if MembershipEntryLink2."Context Period Starting Date" <> 0D then
                MembershipEntryLink."Context Period Starting Date" := MembershipEntryLink2."Context Period Starting Date";
            if MembershipEntryLink2."Context Period Ending Date" <> 0D then
                MembershipEntryLink."Context Period Ending Date" := MembershipEntryLink2."Context Period Ending Date";
        end else begin
            MembershipEntry.SetLoadFields("Valid From Date", "Valid Until Date");
            if MembershipEntry.Get(MembershipEntryLink."Membership Entry No.") then begin
                if MembershipEntry."Valid From Date" <> 0D then
                    MembershipEntryLink."Context Period Starting Date" := MembershipEntry."Valid From Date";
                if MembershipEntry."Valid Until Date" <> 0D then
                    MembershipEntryLink."Context Period Ending Date" := MembershipEntry."Valid Until Date";
            end;
        end;
    end;

    internal procedure HasLink(MembershipEntryNo: Integer; LinkContext: Integer): Boolean
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
    begin
        MembershipEntryLink.SetCurrentKey("Membership Entry No.", Context);
        MembershipEntryLink.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipEntryLink.SetFilter(Context, '=%1', LinkContext);
        exit(not MembershipEntryLink.IsEmpty());
    end;

    // Usually the refund. Only a cancel or regret made at the POS has an amount in BC.
    // Each cancel or regret of the entry writes its own link, so the amount is the total of their POS lines.
    internal procedure FindAmountInclVat(MembershipEntryNo: Integer; LinkContext: Integer; var AmountInclVat: Decimal): Boolean
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        Found: Boolean;
    begin
        AmountInclVat := 0;

        MembershipEntryLink.SetCurrentKey("Membership Entry No.", Context);
        MembershipEntryLink.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipEntryLink.SetFilter(Context, '=%1', LinkContext);
        MembershipEntryLink.SetFilter("Document Type", '=%1', Database::"NPR POS Entry Sales Line");
        MembershipEntryLink.SetLoadFields("Document No.", "Document Line No.");
        if (not MembershipEntryLink.FindSet()) then
            exit(false);

        POSEntrySalesLine.SetCurrentKey("Document No.", "Line No.");
        POSEntrySalesLine.SetLoadFields("Amount Incl. VAT");
        repeat
            POSEntrySalesLine.SetFilter("Document No.", '=%1', MembershipEntryLink."Document No.");
            POSEntrySalesLine.SetFilter("Line No.", '=%1', MembershipEntryLink."Document Line No.");
            if (POSEntrySalesLine.FindFirst()) then begin
                AmountInclVat += POSEntrySalesLine."Amount Incl. VAT";
                Found := true;
            end;
        until (MembershipEntryLink.Next() = 0);

        exit(Found);
    end;

    // The link is written before the cut. A second cancel cuts from the first cut, so the first link holds the end as sold and the last link the earliest cut.
    internal procedure FindCancelledPeriod(MembershipEntryNo: Integer; var CancelledFrom: Date; var CancelledUntil: Date): Boolean
    var
        MembershipEntryLink: Record "NPR MM Membership Entry Link";
    begin
        CancelledFrom := 0D;
        CancelledUntil := 0D;

        MembershipEntryLink.SetCurrentKey("Membership Entry No.", Context);
        MembershipEntryLink.SetFilter("Membership Entry No.", '=%1', MembershipEntryNo);
        MembershipEntryLink.SetFilter(Context, '=%1', MembershipEntryLink.Context::CANCEL);
        MembershipEntryLink.SetFilter("Context Period Starting Date", '<>%1', 0D);
        MembershipEntryLink.SetFilter("Context Period Ending Date", '<>%1', 0D);
        MembershipEntryLink.SetLoadFields("Context Period Starting Date", "Context Period Ending Date");
        if (not MembershipEntryLink.FindFirst()) then
            exit(false);
        CancelledUntil := MembershipEntryLink."Context Period Ending Date";

        MembershipEntryLink.FindLast();
        CancelledFrom := CalcDate('<+1D>', MembershipEntryLink."Context Period Starting Date");
        exit(true);
    end;

    local procedure GetDocumentKeys(var DocumentNo: Code[20]; var DocumentLineNo: Integer; MemberInfoCapture: Record "NPR MM Member Info Capture") Success: Boolean
    begin
        Success := MemberInfoCapture."Receipt No." <> '';
        if not Success then
            exit;

        DocumentNo := MemberInfoCapture."Receipt No.";
        DocumentLineNo := MemberInfoCapture."Line No.";
    end;
}
