codeunit 6184902 "NPR POSAction: Split Bill 2" implements "NPR IPOS Workflow"
{
    Access = Internal;

    procedure Register(WorkflowConfig: Codeunit "NPR POS Workflow Config")
    var
        ActionDescription: Label 'This built-in action opens the split bill view for the table the POS sale belongs to. The view itself runs it to get the table''s bills (waiter pads), to switch the sale to another bill and to move lines between bills.';
    begin
        WorkflowConfig.AddActionDescription(ActionDescription);
        WorkflowConfig.AddJavascript(GetActionScript());
    end;

    procedure RunWorkflow(Step: Text; Context: Codeunit "NPR POS JSON Helper"; FrontEnd: Codeunit "NPR POS Front End Management"; Sale: Codeunit "NPR POS Sale"; SaleLine: Codeunit "NPR POS Sale Line"; PaymentLine: Codeunit "NPR POS Payment Line"; Setup: Codeunit "NPR POS Setup")
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        BusinessLogic: Codeunit "NPR POSAction Split Bill-B";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        BillCards: JsonArray;
    begin
        Sale.GetCurrentSale(SalePOS);
        case Step of
            'SwitchBill':
                BusinessLogic.SwitchBill(Sale, SaleLine, CopyStr(Context.GetString('waiterPadNo'), 1, MaxStrLen(SalePOS."NPRE Pre-Set Waiter Pad No.")));
            'MoveLines':
                BusinessLogic.MoveLines(Sale, SaleLine, Context.GetJToken('bills'));
            'Cards':
                if SalePOS."NPRE Pre-Set Waiter Pad No." <> '' then begin
                    WaiterPad.Get(SalePOS."NPRE Pre-Set Waiter Pad No.");
                    WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, false, true);
                end;
            else begin
                BusinessLogic.OpenScreen(Sale);
                exit;
            end;
        end;
        BusinessLogic.GetBillCards(SalePOS."NPRE Pre-Set Seating Code", BillCards);
        FrontEnd.WorkflowResponse(BillCards);
    end;

    local procedure GetActionScript(): Text
    begin
        exit(
        //###NPR_INJECT_FROM_FILE:POSActionSplitBill2.js###
'let main=async({workflow:e,context:a})=>await e.respond(a.request);'
        );
    end;
}
