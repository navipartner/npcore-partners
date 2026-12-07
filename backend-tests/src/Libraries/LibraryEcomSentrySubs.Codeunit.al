codeunit 85624 "NPR Library Ecom Sentry Subs"
{
    Access = Internal;
    EventSubscriberInstance = Manual;

    var
        _Attempts: Integer;
        _AttemptsByReason: Dictionary of [Text, Integer];
        _WarningTextByReason: Dictionary of [Text, Text];
        _Bound: Boolean;
        _FailBeforeSend: Boolean;
        _OrdersForDefaultReadIsolation: List of [Guid];
        _ExhaustedOrderWarnings: List of [Text];
        _ExhaustedNotificationWarnings: List of [Text];

    procedure Start()
    begin
        Clear(_FailBeforeSend);
        Clear(_Attempts);
        Clear(_AttemptsByReason);
        Clear(_WarningTextByReason);
        Clear(_OrdersForDefaultReadIsolation);
        Clear(_ExhaustedOrderWarnings);
        Clear(_ExhaustedNotificationWarnings);
        if _Bound then
            exit;
        BindSubscription(this);
        _Bound := true;
    end;

    procedure Stop()
    begin
        if not _Bound then
            exit;
        UnbindSubscription(this);
        _Bound := false;
    end;

    procedure SetFailBeforeSend(FailBeforeSend: Boolean)
    begin
        _FailBeforeSend := FailBeforeSend;
    end;

    procedure UseDefaultReadIsolationAfterFailure(OrderId: Guid)
    begin
        _OrdersForDefaultReadIsolation.Add(OrderId);
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR Ecom Sales Header", 'OnAfterModifyEvent', '', false, false)]
    local procedure ResetFailedOrderReadIsolation(var Rec: Record "NPR Ecom Sales Header")
    begin
        if _OrdersForDefaultReadIsolation.Count() = 0 then
            exit;
        if Rec.IsTemporary() or (not _OrdersForDefaultReadIsolation.Contains(Rec.SystemId)) then
            exit;
        // AL Runner needs default isolation to inspect loaded fields on the copy passed to the warning.
        if (Rec."Creation Status" = Rec."Creation Status"::Error) and (Rec.ReadIsolation = IsolationLevel::UpdLock) then
            Rec.ReadIsolation := IsolationLevel::Default;
    end;

    procedure Attempts(): Integer
    begin
        exit(_Attempts);
    end;

    procedure ExhaustedWarningsForOrder(EntryNo: BigInteger): Integer
    begin
        exit(WarningsWithEntryNo(_ExhaustedOrderWarnings, 'e-com.entry_no', EntryNo));
    end;

    procedure ExhaustedWarningsForNotification(EntryNo: BigInteger): Integer
    begin
        exit(WarningsWithEntryNo(_ExhaustedNotificationWarnings, 'e-com.notification.entry_no', EntryNo));
    end;

    local procedure WarningsWithEntryNo(Warnings: List of [Text]; TagName: Text; EntryNo: BigInteger) WarningCount: Integer
    var
        Warning: Text;
        EntryTag: Text;
    begin
        EntryTag := ', ' + TagName + '=' + Format(EntryNo, 0, 9);
        foreach Warning in Warnings do
            if Warning.Contains(EntryTag + ', ') or Warning.EndsWith(EntryTag + ')') then
                WarningCount += 1;
    end;

    procedure Attempts(Reason: Text): Integer
    begin
        if not _AttemptsByReason.ContainsKey(Reason) then
            exit(0);
        exit(_AttemptsByReason.Get(Reason));
    end;

    procedure GetWarningText(Reason: Text) Value: Text
    begin
        if _WarningTextByReason.Get(Reason, Value) then;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Ecom Sentry", 'OnBeforeSendEcomSentryWarning', '', false, false)]
    local procedure SuppressAndCount(WarningText: Text; Reason: Text; var Handled: Boolean)
    var
        InjectedFailureErr: Label 'Injected ecommerce warning send failure', Locked = true;
    begin
        Handled := true;
        case Reason of
            'retries_exhausted':
                _ExhaustedOrderWarnings.Add(WarningText);
            'send_attempts_exhausted':
                _ExhaustedNotificationWarnings.Add(WarningText);
        end;
        _Attempts += 1;
        _WarningTextByReason.Set(Reason, WarningText);
        if _AttemptsByReason.ContainsKey(Reason) then
            _AttemptsByReason.Set(Reason, _AttemptsByReason.Get(Reason) + 1)
        else
            _AttemptsByReason.Add(Reason, 1);
        if _FailBeforeSend then
            Error(InjectedFailureErr);
    end;
}
