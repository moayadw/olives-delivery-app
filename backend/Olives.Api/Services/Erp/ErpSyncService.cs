using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;

namespace Olives.Api.Services.Erp;

/// <summary>
/// Section 17 — sends results back to the ERP in the background.
/// - No duplicates: one idempotency key per invoice per trip.
/// - Retry on failure, up to ErpMaxRetries.
/// - Every request/response is saved in DeliveryIntegrationLog.
/// </summary>
public class ErpSyncService(IServiceScopeFactory scopes, IOptions<DeliveryOptions> options, ILogger<ErpSyncService> log)
    : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        while (!stop.IsCancellationRequested)
        {
            try
            {
                await PushPendingAsync(stop);
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                log.LogError(ex, "ERP sync loop failed");
            }
            await Task.Delay(TimeSpan.FromSeconds(options.Value.ErpSyncIntervalSeconds), stop);
        }
    }

    public async Task PushPendingAsync(CancellationToken ct)
    {
        using var scope = scopes.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OlivesDbContext>();
        var erp = scope.ServiceProvider.GetRequiredService<IErpClient>();

        var invoices = await db.Invoices
            .Include(i => i.Lines).ThenInclude(l => l.Item)
            .Where(i => i.ErpSyncStatus == ErpSyncStatus.Pending || i.ErpSyncStatus == ErpSyncStatus.Failed)
            .Take(50)
            .ToListAsync(ct);

        foreach (var inv in invoices)
        {
            var lastTx = await db.Transactions.Include(t => t.FailureReason).Include(t => t.Proof)
                .Where(t => t.InvoiceId == inv.Id).OrderByDescending(t => t.AttemptNo).FirstOrDefaultAsync(ct);
            if (lastTx is null) continue;

            var key = $"inv-{inv.Id}-trip-{lastTx.TripId}";
            var attempts = await db.IntegrationLogs.CountAsync(l => l.IdempotencyKey == key, ct);
            if (attempts >= options.Value.ErpMaxRetries) continue; // needs manual attention — shows in the integration report

            var reasons = await db.FailureReasons.ToDictionaryAsync(r => r.Id, r => r.Code, ct);
            var collections = await db.Collections.Where(c => c.InvoiceId == inv.Id).ToListAsync(ct);

            var payload = new ErpDeliveryResult(
                inv.ErpInvoiceNo,
                inv.DeliveryStatus.ToString(),
                lastTx.PerformedAt,
                inv.Lines.Select(l => new ErpDeliveryResultLine(
                    l.Item!.ErpCode, l.QtyDelivered, l.QtyReturned,
                    l.FailureReasonId is int r && reasons.TryGetValue(r, out var code) ? code : null)).ToList(),
                lastTx.FailureReason?.Code,
                collections.Select(c => new ErpCollection(c.Method.ToString(), c.Amount, c.ChequeNo ?? c.TransferRef)).ToList(),
                lastTx.Proof is null ? null : $"POD-{lastTx.Proof.Id}");

            var entry = new IntegrationLog
            {
                Direction = "Olives→ERP",
                Operation = "PostDeliveryResult",
                EntityRef = $"Invoice {inv.ErpInvoiceNo}",
                IdempotencyKey = key,
                RequestBody = JsonSerializer.Serialize(payload),
                AttemptNo = attempts + 1,
            };
            try
            {
                entry.ResponseBody = await erp.PostDeliveryResultAsync(payload, key, ct);
                entry.Success = true;
                inv.ErpSyncStatus = ErpSyncStatus.Sent;
            }
            catch (Exception ex)
            {
                entry.Success = false;
                entry.Error = ex.Message;
                inv.ErpSyncStatus = ErpSyncStatus.Failed;
            }
            db.IntegrationLogs.Add(entry);
            await db.SaveChangesAsync(ct);
        }
    }
}
