page 6151294 "NPR TM Ticket Card"
{
    PageType = Card;
    Caption = 'Ticket Card';
    DeleteAllowed = false;
    InsertAllowed = false;
    SourceTable = "NPR TM Ticket";
    UsageCategory = None;
    ContextSensitiveHelpPage = 'docs/entertainment/ticket/intro/';
    layout
    {
        area(Content)
        {
            group(GroupName)
            {
                Editable = false;
                Caption = 'General';

                field("No."; Rec."No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the No. field';
                }
                field("External Ticket No."; Rec."External Ticket No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the External Ticket No. field';
                }
                field(AmountInclVat; Rec.AmountInclVat)
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Amount Incl. VAT field';
                }
                field(AmountExclVat; Rec.AmountExclVat)
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Amount Excl. VAT field';
                }
                field(Blocked; Rec.Blocked)
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Blocked field';
                }
                field("Blocked Date"; Rec."Blocked Date")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Blocked Date field';
                }
            }
            group(Dates)
            {
                Editable = true;
                Caption = 'Ticket Dates';

                field("Document Date"; Rec."Document Date")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Document Date field';
                }
                field("Printed Date"; Rec."Printed Date")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Printed Date field';
                }
                field("Printed DateTime"; Rec."PrintedDateTime")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    Visible = false;
                    ToolTip = 'Specifies the value of the Printed DateTime field';
                }
                group(ValidFrom)
                {
                    Editable = true;
                    Caption = 'Valid From';
                    field("Valid From Date"; Rec."Valid From Date")
                    {
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Valid From Date field';
                    }
                    field("Valid From Time"; Rec."Valid From Time")
                    {
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Valid From Time field';
                    }
                }
                group(ValidTo)
                {
                    Editable = true;
                    Caption = 'Valid Until';
                    field("Valid To Date"; Rec."Valid To Date")
                    {
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Valid To Date field';
                    }
                    field("Valid To Time"; Rec."Valid To Time")
                    {
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Valid To Time field';
                    }
                }
            }

            group(References)
            {
                Caption = 'Ticket References';
                Editable = true;
                field("Sales Header No."; Rec."Sales Header No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Sales Header No. field';
                }
                field("Sales Header Type"; Rec."Sales Header Type")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Sales Header Type field';
                }
                field("Sales Receipt No."; Rec."Sales Receipt No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the POS Receipt No. field';
                }

                field("Ticket Type Code"; Rec."Ticket Type Code")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Ticket Type Code field';
                }
                field("Item No."; Rec."Item No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Item No. field';
                }
                field("Variant Code"; Rec."Variant Code")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Variant Code field';
                    Visible = false;
                }
                field("External Member Card No."; Rec."External Member Card No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the External Member Card No. field';
                }
                field("Customer No."; Rec."Customer No.")
                {
                    ApplicationArea = NPRTicketAdvanced;
                    ToolTip = 'Specifies the value of the Customer No. field';
                }

                group(SoldBy)
                {
                    Caption = 'Sold By';
                    Editable = false;
                    field("Salesperson Code"; Rec."Salesperson Code")
                    {
                        Caption = 'Code';
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Salesperson Code field';
                    }

                    field(SoldByName; _SoldByName)
                    {
                        Caption = 'Name';
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Salesperson Name field';
                    }

                }
                group(CreatedBy)
                {
                    Caption = 'Created By';
                    Editable = false;
                    field(CreatedByCode; _SystemCreatedByCode)
                    {
                        Caption = 'Code';
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Created By Code field';
                    }

                    field(CreatedByName; _SystemCreatedByName)
                    {
                        Caption = 'Name';
                        ApplicationArea = NPRTicketAdvanced;
                        ToolTip = 'Specifies the value of the Created By Name field';
                    }
                }


            }
        }
    }

    actions
    {
        area(Promoted)
        {
            group(Category_Process)
            {
                Caption = 'Process';

                actionref(BlockUnblockTickets_Promoted; "Block/Unblock Tickets") { }
                actionref(RevokeTicket_Promoted; "Revoke Ticket") { }
                actionref(ChangeTicketReservation_Promoted; "Change Ticket Reservation") { }
                actionref(Ticketholder_Promoted; Ticketholder) { }
                actionref(PrintSelectedTickets_Promoted; "Print Selected Tickets") { }
                actionref(PrintNotification_Promoted; Print_Notification) { }
            }
            group(Category_Category4)
            {
                Caption = 'Navigate';

                actionref(AccessEntries_Promoted; "Access Entries") { }
                actionref(TicketRequest_Promoted; "Ticket Request") { }
                actionref(SpeedGateEntryLog_Promoted; SpeedGateEntryLog) { }
                actionref(ViewOnlineTicket_Promoted; "View Online Ticket") { }
                actionref(ViewTicketNotifications_Promoted; "View Ticket Notifications") { }
                actionref(ViewTicketCoupons_Promoted; ViewTicketCoupons) { }
                actionref(Navigate_Promoted; Navigate) { }
                actionref(NavigateToWallet_Promoted; NavigateToWallet) { }
            }
        }
        area(Navigation)
        {
            group(Manage)
            {
                Caption = 'Manage';
                Action("Block/Unblock Tickets")
                {
                    ToolTip = 'Prevents the tickets from being used (reversible).';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Block/Unblock Tickets';
                    Image = Change;

                    trigger OnAction()
                    begin
                        _TicketManagement.ToggleTicketBlock(Rec."No.");
                        ShowStoredTicket();
                    end;
                }
                Action("Revoke Ticket")
                {
                    ToolTip = 'Prevents the tickets from being used (irreversible).';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Revoke Ticket';
                    Image = RemoveLine;

                    trigger OnAction()
                    var
                        Ticket: Record "NPR TM Ticket";
                    begin
                        Ticket.SetRange("No.", Rec."No.");
                        _TicketManagement.RevokeSelectedTickets(Ticket);
                        ShowStoredTicket();
                    end;
                }
                Action("Change Ticket Reservation")
                {
                    Caption = 'Change Ticket Reservation';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    ToolTip = 'Change the time slots that the ticket is valid for. The change applies to all tickets on the same reservation line.';
                    Image = Reserve;

                    trigger OnAction()
                    begin
                        _TicketManagement.ChangeTicketReservation(Rec);
                        ShowStoredTicket();
                    end;
                }

                Action(Ticketholder)
                {
                    ToolTip = 'Edit the ticket holder. The change applies to all tickets in the same reservation.';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Ticket Holder';
                    Image = WIPEntries;

                    trigger OnAction()
                    var
                        ChangeHolderForAllTicketsQst: Label 'Changes to the ticket holder''s details will apply to all tickets in this reservation. Do you want to continue?';
                    begin
                        if (_TicketManagement.ReservationHasMultipleTickets(Rec."Ticket Reservation Entry No.")) then
                            if (not Confirm(ChangeHolderForAllTicketsQst, false)) then
                                exit;

                        _TicketManagement.ChangeTicketHolder(Rec."Ticket Reservation Entry No.");
                        ShowStoredTicket();
                    end;
                }

            }
            group(NavigationGroup)
            {
                Caption = 'Navigate';
                Action("Access Entries")
                {
                    ToolTip = 'Navigate to ticket access entries.';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Access Entries';
                    Image = EntriesList;

                    RunObject = Page "NPR TM Ticket AccessEntry List";
                    RunPageLink = "Ticket No." = field("No.");
                }
                Action("Ticket Request")
                {
                    ToolTip = 'Navigate to Ticket Request.';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Ticket Request';
                    Image = Navigate;

                    trigger OnAction()
                    begin
                        _TicketManagement.DisplayTicketRequest(Rec."Ticket Reservation Entry No.");
                    end;
                }
                Action(SpeedGateEntryLog)
                {
                    ToolTip = 'Navigate to Speed Gate Entry Log.';
                    ApplicationArea = NPRRetail;
                    Caption = 'Speed Gate Entry Log';
                    Image = Navigate;

                    trigger OnAction()
                    begin
                        _TicketManagement.ShowSpeedGateEntryLog(Rec."External Ticket No.");
                    end;

                }
                Action("View Online Ticket")
                {
                    ToolTip = 'Display the ticket as created on ticket server. This can also mark the other tickets in the same reservation as printed.';
                    ApplicationArea = NPRTicketWallet, NPRTicketAdvanced;
                    Caption = 'View Online Ticket';
                    Image = Web;

                    trigger OnAction()
                    var
                        DIYTicketPrint: Codeunit "NPR TM Ticket DIY Ticket Print";
                    begin
                        DIYTicketPrint.ViewOnlineSingleTicket(Rec."No.");
                    end;
                }
                Action("View Ticket Notifications")
                {
                    ToolTip = 'Navigate to ticket notification entries.';
                    ApplicationArea = NPRTicketWallet, NPRTicketAdvanced;
                    Caption = 'View Ticket Notifications';
                    Image = ElectronicNumber;

                    RunObject = Page "NPR TM Ticket Notif. Entry";
                    RunPageLink = "Ticket No." = field("No.");
                }
                Action("ViewTicketCoupons")
                {
                    ToolTip = 'Navigate to ticket related coupons.';
                    ApplicationArea = NPRTicketWallet, NPRTicketAdvanced;
                    Caption = 'View Ticket Coupons';
                    Image = Voucher;

                    RunObject = Page "NPR TM TicketCoupons";
                    RunPageLink = TicketNo = field("No.");
                }
                Action(Navigate)
                {
                    ToolTip = 'Opens the POS sale, invoice, sales order, ecommerce document or Channel Manager order the ticket was sold on.';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Find Sales Transaction';
                    Image = Navigate;

                    trigger OnAction()
                    begin
                        _TicketManagement.ShowTicketSalesTransaction(Rec);
                    end;
                }
                Action(NavigateToWallet)
                {
                    ToolTip = 'Finds wallets where ticket is asset.';
                    ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                    Caption = 'Find Attraction Wallet';
                    Image = Navigate;

                    trigger OnAction()
                    begin
                        _TicketManagement.ShowWalletForAsset(Rec);
                    end;
                }
            }
            Action("Print Selected Tickets")
            {
                ToolTip = 'This action does a print only of the selected tickets.';
                ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                Caption = 'Print';
                Image = Print;

                trigger OnAction()
                begin
                    _TicketManagement.PrintTicketFromPage(Rec."No.");
                    ShowStoredTicket();
                end;
            }

            Action("Print_Notification")
            {
                ToolTip = 'Print the ticket via the notification subsystem, creating digital tickets. This can also mark the other tickets in the same reservation as printed.';
                ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                Caption = 'Print (incl. digital)';
                Image = Print;

                trigger OnAction()
                begin
                    _TicketManagement.PrintTicketInclDigital(Rec."No.");
                    ShowStoredTicket();
                end;
            }

            Action(TicketAccessInformation)
            {
                ToolTip = 'This tool will show access information on the specific ticket, this helps to understand under what circumstances, and when the ticket will be valid for admission. This is only information; no admission data will be stored.';
                ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                Caption = 'Ticket Access Information';
                Image = Calendar;

                trigger OnAction()
                begin
                    _TicketManagement.ShowTicketAccess(Rec);
                end;
            }
            action("Check Ticket")
            {
                ToolTip = 'This tool allows for a simulation of admission, on a specified date and time, giving a response as if the ticket was validated by ticket holder. With this you can make sure a ticket works as expected when the guest arrives in the future.';
                ApplicationArea = NPRTicketEssential, NPRTicketAdvanced;
                Caption = 'Ticket Admission Simulation';
                Image = CalcWorkCenterCalendar;

                trigger OnAction()
                begin
                    _TicketManagement.TicketAdmissionSimulation(Rec);
                end;
            }

        }
    }

    var

        _SystemCreatedByName: Text[100];
        _SystemCreatedByCode: Code[50];
        _SoldByName: Text[100];
        _TicketManagement: Codeunit "NPR TM Ticket Management";


    trigger OnAfterGetRecord()
    begin
        _SystemCreatedByCode := GetUserCode(Rec.SystemCreatedBy);
        _SystemCreatedByName := GetUserName(Rec.SystemCreatedBy);

        if (Rec."Salesperson Code" <> _SystemCreatedByCode) then
            _SoldByName := GetSoldByName(Rec."Salesperson Code")
        else
            _SoldByName := _SystemCreatedByName;
    end;

    local procedure GetUserName(UserId: Guid): Text[100]
    var
        User: Record User;
    begin
        if (User.Get(UserId)) then begin
            if (User."Full Name" <> '') then
                exit(User."Full Name");
            exit(User."User Name");
        end;

        exit('--');
    end;

    local procedure GetUserCode(UserId: Guid): Code[50]
    var
        User: Record User;
    begin
        if (User.Get(UserId)) then
            exit(User."User Name");

        exit('--');
    end;

    local procedure GetSoldByName(SalespersonCode: Code[20]): Text[100]
    var
        Salesperson: Record "Salesperson/Purchaser";
    begin
        if (Salesperson.Get(SalespersonCode)) then
            exit(Salesperson.Name);

        exit('--');
    end;

    local procedure ShowStoredTicket()
    var
        StoredTicket: Record "NPR TM Ticket";
    begin
        if (Rec.IsTemporary()) then begin
            StoredTicket.Get(Rec."No.");
            Rec.TransferFields(StoredTicket);
            Rec.Modify();
        end else
            Rec.Get(Rec."No.");
        CurrPage.Update(false);
    end;
}