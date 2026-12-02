import { WebSocketServer } from 'ws';

/**
 * Local mock Hardware Connector WebSocket server matching Dragonglass's real
 * HardwareConnector client (`ws://127.0.0.1:60992`).
 *
 * - Acknowledges every inbound message (`Type: "Acknowledgement"`).
 * - Handles `EFTMock` requests (Transaction, Open, Close, Void, Lookup, VerifySetup, RequestCancel)
 *   and replies with realistic `UpdateDisplay` + `Transaction` payloads accepted by
 *   `NPR EFT Mock Client Prot.`.
 * - Handles printer/cash-drawer handlers (`PrintJob`, etc.) and records all captured print jobs.
 */
export async function startMockHardwareConnector({
  host = '127.0.0.1',
  port = 60992,
  eftMode = 'approve',
} = {}) {
  let currentEftMode = eftMode;
  let serverMsgId = 1;
  const receivedMessages = [];
  const printJobs = [];

  const wss = new WebSocketServer({ host, port });

  await new Promise((resolve, reject) => {
    wss.once('listening', resolve);
    wss.once('error', reject);
  });

  wss.on('connection', (ws) => {
    ws.on('message', (raw) => {
      let msg;
      try {
        msg = JSON.parse(raw.toString('utf8'));
      } catch {
        return;
      }
      receivedMessages.push(msg);

      if (msg.Type === 'Acknowledgement') return;

      // Always send Acknowledgement matching client's message Id.
      ws.send(
        JSON.stringify({
          Id: serverMsgId++,
          Type: 'Acknowledgement',
          AcknowledgeId: msg.Id,
        })
      );

      if (msg.Type !== 'Handler') return;

      const handlerName = msg.HandlerName ?? msg.Handler ?? '';
      const content = msg.HandlerContent ?? {};

      if (content && typeof content.PrintJob === 'string') {
        printJobs.push(content.PrintJob);
      }

      if (handlerName === 'EFTMock') {
        const reqType = content.Type ?? 'Transaction';
        if (reqType === 'RequestCancel') {
          ws.send(
            JSON.stringify({
              Id: serverMsgId++,
              Type: 'Handler',
              Context: msg.Context,
              HandlerName: handlerName,
              HandlerContent: {
                Type: 'Transaction',
                Success: false,
                ResultCode: 1,
                ResultString: 'Aborted by operator',
                AmountOut: 0,
                ExternalReferenceNo: `MOCK-ABORT-${content.EntryNo ?? 0}`,
                ExternalResultReceived: true,
                ExecutingAssemblyVersion: '1.0.0.0',
              },
            })
          );
          return;
        }

        if (reqType === 'Transaction' || reqType === 'Void' || reqType === 'Lookup') {
          ws.send(
            JSON.stringify({
              Id: serverMsgId++,
              Type: 'Handler',
              Context: msg.Context,
              HandlerName: handlerName,
              HandlerContent: {
                Type: 'UpdateDisplay',
                DisplayLine: 'Authorizing mock EFT...',
              },
            })
          );

          const approved = currentEftMode === 'approve';
          ws.send(
            JSON.stringify({
              Id: serverMsgId++,
              Type: 'Handler',
              Context: msg.Context,
              HandlerName: handlerName,
              HandlerContent: {
                Type: reqType,
                Success: approved,
                ResultCode: approved ? 0 : 5,
                ResultString: approved ? 'Approved' : 'Declined',
                AmountOut: approved ? Number(content.AmountIn ?? 0) : 0,
                ExternalReferenceNo: `MOCK-REF-${content.EntryNo ?? 0}`,
                ExternalResultReceived: true,
                ExecutingAssemblyVersion: '1.0.0.0',
              },
            })
          );
          return;
        }

        // Open / Close / VerifySetup / BalanceEnquiry / Reprint
        ws.send(
          JSON.stringify({
            Id: serverMsgId++,
            Type: 'Handler',
            Context: msg.Context,
            HandlerName: handlerName,
            HandlerContent: {
              Type: reqType,
              Success: true,
              ResultCode: 0,
              ResultString: 'OK',
              ExecutingAssemblyVersion: '1.0.0.0',
            },
          })
        );
        return;
      }

      // Generic handler response (RawPrinter, CashDrawer, etc.)
      ws.send(
        JSON.stringify({
          Id: serverMsgId++,
          Type: 'Handler',
          Context: msg.Context,
          HandlerName: handlerName,
          HandlerContent: {
            Success: true,
          },
        })
      );
    });
  });

  const addr = wss.address();
  const actualPort = typeof addr === 'object' && addr ? addr.port : port;

  return {
    port: actualPort,
    receivedMessages,
    printJobs,
    setEftMode(mode) {
      currentEftMode = mode;
    },
    clearLogs() {
      receivedMessages.length = 0;
      printJobs.length = 0;
    },
    async close() {
      for (const client of wss.clients) {
        try {
          client.terminate();
        } catch {
          // ignore
        }
      }
      await new Promise((resolve) => wss.close(() => resolve()));
    },
  };
}
