using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;
using Olives.Api.Dtos;
using Olives.Api.Services.Erp;

namespace Olives.Api.Services;

/// <summary>Changes the delivery status and always writes DeliveryStatusHistory.</summary>
public class StatusService(OlivesDbContext db)
{
    public void SetStatus(InvoiceHeader invoice, DeliveryStatus to, int? userId, string? note = null)
    {
        if (invoice.DeliveryStatus == to) return;
        db.StatusHistory.Add(new StatusHistory
        {
            InvoiceId = invoice.Id,
            FromStatus = invoice.DeliveryStatus,
            ToStatus = to,
            ChangedByUserId = userId,
            Note = note,
        });
        invoice.DeliveryStatus = to;
    }

    public void Audit(int? userId, string action, string entity, object id, object? details = null) =>
        db.AuditLogs.Add(new AuditLog
        {
            UserId = userId,
            Action = action,
            EntityName = entity,
            EntityId = id.ToString() ?? "",
            Details = details is null ? null : JsonSerializer.Serialize(details),
        });
}

public class InvoiceService(OlivesDbContext db, IErpClient erp, StatusService status, CurrentUser me)
{
    /// <summary>Phase 1 — import invoices (and their customers/items) from the ERP.</summary>
    public async Task<ImportResult> ImportFromErpAsync(CancellationToken ct = default)
    {
        int newCustomers = 0, newItems = 0, newInvoices = 0, skipped = 0;
        var companyId = me.CompanyId;

        // 1) Customers
        var zones = await db.Zones.Where(z => z.CompanyId == companyId).ToListAsync(ct);
        foreach (var c in await erp.GetCustomersAsync(ct))
        {
            var existing = await db.Customers.FirstOrDefaultAsync(x => x.CompanyId == companyId && x.ErpCode == c.Code, ct);
            var zoneId = zones.FirstOrDefault(z => z.Name == c.Zone)?.Id;
            if (existing is null)
            {
                db.Customers.Add(new Customer
                {
                    CompanyId = companyId, ErpCode = c.Code, Name = c.Name, Phone = c.Phone,
                    Address = c.Address, Latitude = c.Lat, Longitude = c.Lng, ZoneId = zoneId,
                });
                newCustomers++;
            }
            else
            {
                existing.Name = c.Name; existing.Phone = c.Phone; existing.Address = c.Address;
                existing.Latitude = c.Lat; existing.Longitude = c.Lng; existing.ZoneId = zoneId ?? existing.ZoneId;
            }
        }

        // 2) Items
        foreach (var i in await erp.GetItemsAsync(ct))
        {
            var existing = await db.Items.FirstOrDefaultAsync(x => x.ErpCode == i.Code, ct);
            if (existing is null)
            {
                db.Items.Add(new Item
                {
                    ErpCode = i.Code, Name = i.Name, Unit = i.Unit,
                    UnitWeightKg = i.UnitWeightKg, UnitVolumeM3 = i.UnitVolumeM3, Barcode = i.Barcode,
                });
                newItems++;
            }
        }
        await db.SaveChangesAsync(ct);

        // 3) Invoices
        var since = await db.Invoices.Where(x => x.CompanyId == companyId).MaxAsync(x => (DateTime?)x.ImportedAt, ct);
        var erpInvoices = await erp.GetNewInvoicesAsync(since, ct);
        var customers = await db.Customers.Where(x => x.CompanyId == companyId).ToDictionaryAsync(x => x.ErpCode, ct);
        var items = await db.Items.ToDictionaryAsync(x => x.ErpCode, ct);
        var warehouses = await db.Warehouses.ToDictionaryAsync(x => x.ErpCode, ct);

        foreach (var inv in erpInvoices)
        {
            if (await db.Invoices.AnyAsync(x => x.CompanyId == companyId && x.ErpInvoiceNo == inv.InvoiceNo, ct))
            {
                skipped++;
                continue;
            }
            if (!customers.TryGetValue(inv.CustomerCode, out var customer) ||
                !warehouses.TryGetValue(inv.WarehouseCode, out var warehouse))
            {
                skipped++;
                continue; // TODO: log to IntegrationLog as a rejected record
            }

            var header = new InvoiceHeader
            {
                CompanyId = companyId,
                ErpInvoiceNo = inv.InvoiceNo,
                InvoiceDate = inv.Date,
                CustomerId = customer.Id,
                DeliveryAddress = inv.DeliveryAddress,
                PaymentType = inv.PaymentType,
                RequiredDeliveryDate = inv.RequiredDeliveryDate,
                WarehouseId = warehouse.Id,
                Priority = inv.Priority,
                PaymentStatus = inv.PaymentType == PaymentMethod.Credit ? PaymentStatus.Credit : PaymentStatus.NotCollected,
            };
            foreach (var l in inv.Lines)
            {
                var item = items[l.ItemCode];
                header.Lines.Add(new InvoiceLine
                {
                    ItemId = item.Id, Unit = l.Unit, QtyOrdered = l.Qty, UnitPrice = l.UnitPrice,
                    TaxAmount = l.Tax, BatchNo = l.BatchNo,
                    WeightKg = l.Qty * item.UnitWeightKg, VolumeM3 = l.Qty * item.UnitVolumeM3,
                });
            }
            // The ERP total is the official value; compute it only if the ERP didn't send one.
            header.TotalValue = inv.Total > 0 ? inv.Total : header.Lines.Sum(l => l.QtyOrdered * l.UnitPrice + l.TaxAmount);
            header.TotalWeightKg = header.Lines.Sum(l => l.WeightKg);
            header.TotalVolumeM3 = header.Lines.Sum(l => l.VolumeM3);

            db.Invoices.Add(header);
            await db.SaveChangesAsync(ct);
            db.StatusHistory.Add(new StatusHistory
            {
                InvoiceId = header.Id, ToStatus = DeliveryStatus.Pending, ChangedByUserId = me.UserId, Note = "Imported from ERP",
            });
            newInvoices++;
        }

        db.IntegrationLogs.Add(new IntegrationLog
        {
            Direction = "ERP→Olives", Operation = "ImportInvoices", IdempotencyKey = Guid.NewGuid().ToString(),
            Success = true, AttemptNo = 1,
            ResponseBody = JsonSerializer.Serialize(new { newInvoices, skipped, newCustomers, newItems }),
        });
        await db.SaveChangesAsync(ct);
        return new ImportResult(newInvoices, skipped, newCustomers, newItems);
    }

    public async Task<List<InvoiceListItem>> ListAsync(DeliveryStatus? status, int? warehouseId, string? search)
    {
        var q = db.Invoices.AsNoTracking().Where(x => x.CompanyId == me.CompanyId);
        if (status is not null) q = q.Where(x => x.DeliveryStatus == status);
        if (warehouseId is not null) q = q.Where(x => x.WarehouseId == warehouseId);
        if (!string.IsNullOrWhiteSpace(search))
            q = q.Where(x => x.ErpInvoiceNo.Contains(search) || x.Customer!.Name.Contains(search));

        return await q.OrderBy(x => x.Priority).ThenBy(x => x.RequiredDeliveryDate)
            .Select(x => new InvoiceListItem(
                x.Id, x.ErpInvoiceNo, x.InvoiceDate, x.Customer!.Name, x.Customer.Zone != null ? x.Customer.Zone.Name : null,
                x.TotalValue, x.TotalWeightKg, x.PaymentType, x.Priority, x.RequiredDeliveryDate, x.Warehouse!.Name,
                x.DeliveryStatus, x.PaymentStatus, x.ErpSyncStatus,
                db.TripInvoices.Where(t => t.InvoiceId == x.Id && t.IsActive && t.Trip!.Status != TripStatus.Closed)
                    .Select(t => t.Trip!.TripNo).FirstOrDefault()))
            .ToListAsync();
    }

    public async Task<InvoiceDetail> GetAsync(int id)
    {
        var x = await db.Invoices.AsNoTracking()
            .Include(i => i.Customer).ThenInclude(c => c!.Zone)
            .Include(i => i.Warehouse)
            .Include(i => i.Lines).ThenInclude(l => l.Item)
            .FirstOrDefaultAsync(i => i.Id == id && i.CompanyId == me.CompanyId)
            ?? throw new NotFoundException("Invoice");

        var history = await db.StatusHistory.AsNoTracking().Where(h => h.InvoiceId == id).OrderBy(h => h.CreatedAt)
            .Select(h => new StatusHistoryDto(h.FromStatus, h.ToStatus, h.CreatedAt, h.Note)).ToListAsync();

        return new InvoiceDetail(ToListItem(x), x.DeliveryAddress, Mapping.ToDto(x.Customer!),
            x.Lines.Select(Mapping.ToDto).ToList(), history);
    }

    /// <summary>Cancel an invoice that is not on an active trip (e.g. cancelled in the ERP).</summary>
    public async Task CancelAsync(int id, string reason)
    {
        var inv = await db.Invoices.FirstOrDefaultAsync(i => i.Id == id && i.CompanyId == me.CompanyId)
                  ?? throw new NotFoundException("Invoice");
        if (await db.TripInvoices.AnyAsync(t => t.InvoiceId == id && t.IsActive))
            throw new BusinessException("Remove the invoice from its trip before cancelling it.", 409);
        status.SetStatus(inv, DeliveryStatus.Cancelled, me.UserId, reason);
        status.Audit(me.UserId, "CancelInvoice", nameof(InvoiceHeader), id, new { reason });
        await db.SaveChangesAsync();
    }

    /// <summary>
    /// Partially delivered invoice → send the chosen returned quantities again (e.g. replace damaged or expired
    /// items). Those quantities become "remaining" again, so the next trip loads and delivers only them, and the
    /// driver collects only their value. Lines not chosen stay returned (final). Allowed after the trip is closed,
    /// i.e. once the warehouse has checked the returned goods in.
    /// </summary>
    public async Task RedeliverAsync(int id, RedeliverRequest req)
    {
        var inv = await db.Invoices.Include(i => i.Lines).ThenInclude(l => l.Item)
                      .FirstOrDefaultAsync(i => i.Id == id && i.CompanyId == me.CompanyId)
                  ?? throw new NotFoundException("Invoice");
        if (inv.DeliveryStatus != DeliveryStatus.PartiallyDelivered)
            throw new BusinessException("Only partially delivered invoices can be sent again.", 409);

        var link = await db.TripInvoices.Include(t => t.Trip).FirstOrDefaultAsync(t => t.InvoiceId == id && t.IsActive);
        if (link is not null && link.Trip!.Status != TripStatus.Closed)
            throw new BusinessException($"Close trip {link.Trip.TripNo} first, so the returned goods are checked in.", 409);

        var chosen = req.Lines.Where(l => l.Qty > 0).ToList();
        if (chosen.Count == 0) throw new BusinessException("Choose at least one item to send again.");

        var summary = new List<string>();
        foreach (var c in chosen)
        {
            var il = inv.Lines.FirstOrDefault(l => l.Id == c.InvoiceLineId)
                     ?? throw new NotFoundException($"Invoice line {c.InvoiceLineId}");
            if (c.Qty > il.QtyReturned)
                throw new BusinessException($"{il.Item?.Name}: only {il.QtyReturned:0.##} were returned.");
            il.QtyReturned -= c.Qty;                         // back to "remaining" → loaded on the next trip
            if (il.QtyReturned == 0) il.FailureReasonId = null;
            summary.Add($"{c.Qty:0.##} {il.Item?.Name}");
        }

        if (link is not null) link.IsActive = false;         // free it for a new trip; the old attempt stays in history
        inv.ErpSyncStatus = ErpSyncStatus.NotReady;           // the ERP gets the final result when the new trip closes
        var note = "Send again: " + string.Join(", ", summary) + (string.IsNullOrWhiteSpace(req.Note) ? "" : $" — {req.Note}");
        status.SetStatus(inv, DeliveryStatus.Rescheduled, me.UserId, note);
        status.Audit(me.UserId, "RedeliverInvoice", nameof(InvoiceHeader), id, req);
        await db.SaveChangesAsync();
    }

    private static InvoiceListItem ToListItem(InvoiceHeader x) => new(
        x.Id, x.ErpInvoiceNo, x.InvoiceDate, x.Customer!.Name, x.Customer.Zone?.Name, x.TotalValue, x.TotalWeightKg,
        x.PaymentType, x.Priority, x.RequiredDeliveryDate, x.Warehouse!.Name, x.DeliveryStatus, x.PaymentStatus, x.ErpSyncStatus);
}

public static class Mapping
{
    public static CustomerDto ToDto(Customer c) =>
        new(c.Id, c.ErpCode, c.Name, c.Phone, c.Address, c.Latitude, c.Longitude, c.Zone?.Name);

    public static InvoiceLineDto ToDto(InvoiceLine l) =>
        new(l.Id, l.ItemId, l.Item?.Name ?? "", l.Unit, l.QtyOrdered, l.QtyDelivered, l.QtyReturned,
            l.QtyRemaining, l.UnitPrice, l.TaxAmount, l.WeightKg);

    /// <summary>
    /// Part of an invoice total that is still to deliver. Untouched invoice → the full (official ERP) total;
    /// otherwise each line's amount scaled to its remaining quantity.
    /// </summary>
    public static decimal Remaining(InvoiceHeader inv, decimal fullTotal, Func<InvoiceLine, decimal> lineAmount) =>
        inv.Lines.All(l => l.QtyRemaining == l.QtyOrdered)
            ? fullTotal
            : Math.Round(inv.Lines.Sum(l => l.QtyOrdered == 0 ? 0 : lineAmount(l) * l.QtyRemaining / l.QtyOrdered), 3);

    /// <summary>Value of a quantity of a line, including its share of tax.</summary>
    public static decimal ValueOf(InvoiceLine l, decimal qty) =>
        l.QtyOrdered == 0 ? 0 : qty * l.UnitPrice + l.TaxAmount * (qty / l.QtyOrdered);
}
