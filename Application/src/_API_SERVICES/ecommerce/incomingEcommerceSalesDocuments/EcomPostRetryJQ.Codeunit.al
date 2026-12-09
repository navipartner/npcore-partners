codeunit 6184747 "NPR Ecom Post Retry JQ"
{
    Access = Internal;
    TableNo = "Job Queue Entry";

    trigger OnRun()
    begin
        RetryFailedPostings(Rec);
    end;

    local procedure RetryFailedPostings(JobQueueEntry: Record "Job Queue Entry")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomPostRetry: Codeunit "NPR Ecom Post Retry";
        EcomJobManagement: Codeunit "NPR Ecom Job Management";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        RunErrorText: Text;
    begin
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("Creation Status", EcomSalesHeader."Creation Status"::Created);
        EcomSalesHeader.SetRange("Virtual Items Exist", true);
        EcomSalesHeader.SetRange("Posting Status", EcomSalesHeader."Posting Status"::Pending);
        EcomSalesHeader.SetRange("API Version Date", EcomSalesDocImplV2.GetApiVersion());
        EcomSalesHeader.SetFilter("Posting Retry Count", '<%1', EcomPostRetry.MaxPostingRetries());
        if not EcomSalesHeader.FindSet() then
            exit;

        repeat
            if EcomJobManagement.ShouldSoftExit(JobQueueEntry.ID) then
                exit;
            Clear(EcomPostRetry);
            if not EcomPostRetry.Run(EcomSalesHeader) then begin
                RunErrorText := GetLastErrorText();
                EcomSentry.LogRunFailure(EcomSentry.PostRetryStage(), EcomSalesHeader);
                EcomPostRetry.SaveRetryRunError(EcomSalesHeader, RunErrorText);
            end;
            EcomPostRetry.WarnIfJustExhausted(EcomSalesHeader);
            EcomSentry.FlushLeftoverTransaction();
            Commit();
        until EcomSalesHeader.Next() = 0;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Job Queue Management", OnRefreshNPRJobQueueList, '', false, false)]
    local procedure RefreshJobQueueEntry()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        JobQueueEntry: Record "Job Queue Entry";
        JobQueueManagement: Codeunit "NPR Job Queue Management";
        JobDescriptionLbl: Label 'Retry Posting of Ecommerce Sales Orders', MaxLength = 250;
    begin
        if EcomSalesHeader.IsEmpty() then begin
            JobQueueManagement.CancelNpManagedJobs(JobQueueEntry."Object Type to Run"::Codeunit, Codeunit::"NPR Ecom Post Retry JQ");
            exit;
        end;

        JobQueueManagement.SetAutoRescheduleAndNotifyOnError(true, 30, '');
        JobQueueManagement.SetProtected(true);
        if JobQueueManagement.InitRecurringJobQueueEntry(
            JobQueueEntry."Object Type to Run"::Codeunit,
            Codeunit::"NPR Ecom Post Retry JQ",
            '',
            JobDescriptionLbl,
            JobQueueManagement.NowWithDelayInSeconds(360),
            1,
            '',
            JobQueueEntry)
        then
            JobQueueManagement.StartJobQueueEntry(JobQueueEntry);
    end;
}
