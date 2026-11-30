using Microsoft.EntityFrameworkCore;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;
using Olives.Api.Dtos;

namespace Olives.Api.Services;

/// <summary>
/// Section 14 — trip settlement.
/// Example from the document: loaded 10,000 → returned 1,500 → delivered 8,500 → credit 3,500
/// → required 5,000 → collected 5,000 → difference 0.
/// The trip closes only after the warehouse confirms returns and the accountant confirms the money.
/// </summary>
public class SettlementService(OlivesDbContext db, StatusService status, CurrentUser me)
{
    public async Task<SettlementDto> BuildAsync(int tripId)
    {
        var trip = await db.Trips.FirstOrDefaultAsync(t => t.Id == tripId && t.CompanyId == me.CompanyId)
                   ?? throw new NotFoundException("Trip");
        if (trip.Status is not (TripStatus.Settling or TripStatus.Closed))
            throw new BusinessException("Settlement starts after the driver ends the trip.", 409);

        var s = await db.Settlements.Include(x => x.Lines).FirstOrDefaultAsync(x => x.TripId == tripId);
        if (s is null)
        {
            s = new SettlementHeader { TripId = tripId };
            db.Settlements.Add(s);
        }
        if (trip.Status == TripStatus.Closed) return await GetAsync(tripId); // frozen

             // Include must come before the filter (EF can't Include after Select-ing a navigation).
        var invoices = await db.Invoices.Include(i => i.Lines)
            .Where(i => db.TripInvoices.Any(t => t.TripId == tripId && t.IsActive && t.InvoiceId == i.Id))
            .ToListAsync();
        var lineById = invoices.SelectMany(i => i.Lines).ToDictionary(l => l.Id);
        var invoiceByLine = invoices.SelectMany(i => i.Lines.Select(l => (l.Id, i))).ToDictionary(x => x.Id, x => x.i);

        var txLines = await db.Transactions.Where(t => t.TripId == tripId)
            .SelectMany(t => t.Lines).ToListAsync();

        decimal delivered = 0, credit = 0;
        foreach (var tl in txLines)
        {
            var il = lineById[tl.InvoiceLineId];
            var value = Mapping.ValueOf(il, tl.QtyDelivered);
            delivered += value;
            if (invoiceByLine[il.Id].PaymentType == PaymentMethod.Credit) credit += value;
        }

        s.LoadedValue = trip.TotalValue;   // what went on the truck (a redelivery carries only part of its invoice)
        s.DeliveredValue = Math.Round(delivered, 3);
        s.ReturnedValue = s.LoadedValue - s.DeliveredValue;
        s.CreditSales = Math.Round(credit, 3);
        s.RequiredCollection = s.DeliveredValue - s.CreditSales;
        s.CollectedAmount = await db.Collections.Where(c => c.TripId == tripId).SumAsync(c => c.Amount);
        s.Difference = s.RequiredCollection - s.CollectedAmount;

        // Goods that should come back to the warehouse, per item
        var expected = txLines.Where(l => l.QtyReturned > 0)
            .GroupBy(l => lineById[l.InvoiceLineId].ItemId)
            .ToDictionary(g => g.Key, g => g.Sum(l => l.QtyReturned));
        foreach (var (itemId, qty) in expected)
        {
            var line = s.Lines.FirstOrDefault(l => l.ItemId == itemId);
            if (line is null) s.Lines.Add(new SettlementLine { ItemId = itemId, QtyExpectedBack = qty });
            else line.QtyExpectedBack = qty;
        }

        await db.SaveChangesAsync();
        return await GetAsync(tripId);
    }

    public async Task<SettlementDto> GetAsync(int tripId)
    {
        var trip = await db.Trips.AsNoTracking().FirstOrDefaultAsync(t => t.Id == tripId && t.CompanyId == me.CompanyId)
                   ?? throw new NotFoundException("Trip");
        var s = await db.Settlements.AsNoTracking().Include(x => x.Lines).ThenInclude(l => l.Item)
                    .FirstOrDefaultAsync(x => x.TripId == tripId)
                ?? throw new BusinessException("No settlement for this trip yet.", 404);

        var blockers = new List<string>();
        if (trip.Status != TripStatus.Settling) blockers.Add($"Trip is {trip.Status}.");
        if (s.WarehouseConfirmedAt is null) blockers.Add("Warehouse has not confirmed the returned goods.");
        if (s.Lines.Any(l => l.QtyReceivedBack != l.QtyExpectedBack) && s.WarehouseConfirmedAt is not null)
            blockers.Add("Returned goods received don't match what should come back.");
        if (s.AccountantConfirmedAt is null) blockers.Add("Accountant has not confirmed the money.");
        if (s.Difference != 0) blockers.Add($"Money difference is {s.Difference:0.###}.");

        return new SettlementDto(tripId, trip.TripNo, s.LoadedValue, s.DeliveredValue, s.ReturnedValue, s.CreditSales,
            s.RequiredCollection, s.CollectedAmount, s.Difference, s.WarehouseConfirmedAt, s.AccountantConfirmedAt,
            s.Lines.Select(l => new SettlementLineDto(l.ItemId, l.Item!.Name, l.QtyExpectedBack, l.QtyReceivedBack)).ToList(),
            blockers.Count == 0, blockers);
    }

    /// <summary>أمين المستودع — confirms the returned goods were received.</summary>
    public async Task<SettlementDto> ConfirmReturnsAsync(int tripId, ConfirmReturnsRequest req)
    {
        await BuildAsync(tripId);
        var s = await db.Settlements.Include(x => x.Lines).FirstAsync(x => x.TripId == tripId);
        foreach (var r in req.Items)
        {
            var line = s.Lines.FirstOrDefault(l => l.ItemId == r.ItemId) ?? throw new NotFoundException($"Return line for item {r.ItemId}");
            line.QtyReceivedBack = r.QtyReceivedBack;
        }
        s.WarehouseConfirmedBy = me.UserId;
        s.WarehouseConfirmedAt = DateTime.UtcNow;

        // Failed invoices are now physically back → Returned
        var failed = await db.TripInvoices.Where(t => t.TripId == tripId && t.IsActive && t.Invoice!.DeliveryStatus == DeliveryStatus.FailedDelivery)
            .Select(t => t.Invoice!).ToListAsync();
        foreach (var inv in failed) status.SetStatus(inv, DeliveryStatus.Returned, me.UserId, "Received back at warehouse");

        status.Audit(me.UserId, "ConfirmReturns", nameof(SettlementHeader), s.Id, req);
        await db.SaveChangesAsync();
        return await GetAsync(tripId);
    }

    /// <summary>المحاسب — confirms the money was handed in.</summary>
    public async Task<SettlementDto> ConfirmMoneyAsync(int tripId)
    {
        await BuildAsync(tripId);
        var s = await db.Settlements.FirstAsync(x => x.TripId == tripId);
        s.AccountantConfirmedBy = me.UserId;
        s.AccountantConfirmedAt = DateTime.UtcNow;
        status.Audit(me.UserId, "ConfirmMoney", nameof(SettlementHeader), s.Id, new { s.CollectedAmount, s.Difference });
        await db.SaveChangesAsync();
        return await GetAsync(tripId);
    }

    /// <summary>Rule: the trip can't close before every invoice, good and amount is handled.</summary>
    public async Task<SettlementDto> CloseAsync(int tripId)
    {
        var dto = await GetAsync(tripId);
        if (!dto.CanClose) throw new BusinessException("Can't close: " + string.Join(" ", dto.Blockers), 409);

        var trip = await db.Trips.FirstAsync(t => t.Id == tripId);
        trip.Status = TripStatus.Closed;

        var links = await db.TripInvoices.Include(t => t.Invoice).Where(t => t.TripId == tripId && t.IsActive).ToListAsync();
        foreach (var l in links)
        {
            var inv = l.Invoice!;
            if (inv.DeliveryStatus == DeliveryStatus.Rescheduled)
            {
                // Free it for a new trip; this trip's attempt stays in history.
                l.IsActive = false;
                continue;
            }
            // Final result → ready to be sent to the ERP
            inv.ErpSyncStatus = ErpSyncStatus.Pending;
        }

        status.Audit(me.UserId, "CloseTrip", nameof(TripHeader), tripId);
        await db.SaveChangesAsync();
        return await GetAsync(tripId);
    }
}
