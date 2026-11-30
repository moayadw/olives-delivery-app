using Microsoft.EntityFrameworkCore;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;
using Olives.Api.Dtos;

namespace Olives.Api.Services;

/// <summary>Section 08 — combined loading sheet, barcode verification, double confirmation.</summary>
public class LoadingService(OlivesDbContext db, StatusService status, CurrentUser me)
{
    /// <summary>Warehouse starts preparing: builds the combined sheet and moves invoices to Preparing.</summary>
    public async Task<LoadingSheetDto> StartPreparingAsync(int tripId)
    {
        var trip = await LoadTripAsync(tripId);
        if (trip.Status != TripStatus.Assigned)
            throw new BusinessException($"Trip is {trip.Status}; preparing starts from Assigned.", 409);

        var links = await db.TripInvoices.Include(t => t.Invoice).ThenInclude(i => i!.Lines)
            .Where(t => t.TripId == tripId && t.IsActive).ToListAsync();
        if (links.Count == 0) throw new BusinessException("The trip has no invoices.");

        var loading = new LoadingHeader { TripId = tripId };
        // Sum every item across all invoices (e.g. orange juice 20 + 15 + 10 = 45)
        // Only what is still to deliver: a redelivered invoice brings just its resent items.
        foreach (var g in links.SelectMany(l => l.Invoice!.Lines).Where(l => l.QtyRemaining > 0).GroupBy(l => l.ItemId))
            loading.Lines.Add(new LoadingLine { ItemId = g.Key, QtyRequired = g.Sum(l => l.QtyRemaining) });
        db.Loadings.Add(loading);

        foreach (var l in links) status.SetStatus(l.Invoice!, DeliveryStatus.Preparing, me.UserId);
        trip.Status = TripStatus.Loading;
        await db.SaveChangesAsync();
        return await GetSheetAsync(tripId);
    }

    public async Task<LoadingSheetDto> GetSheetAsync(int tripId)
    {
        var trip = await LoadTripAsync(tripId);
        var loading = await db.Loadings.AsNoTracking().Include(l => l.Lines).ThenInclude(l => l.Item)
                          .FirstOrDefaultAsync(l => l.TripId == tripId)
                      ?? throw new BusinessException("Loading has not started for this trip.", 404);
        var invoiceNos = await db.TripInvoices.Where(t => t.TripId == tripId && t.IsActive)
            .Select(t => t.Invoice!.ErpInvoiceNo).ToListAsync();

        return new LoadingSheetDto(trip.Id, trip.TripNo, invoiceNos,
            loading.Lines.Select(l => new LoadingLineDto(l.ItemId, l.Item!.Name, l.Item.Unit, l.Item.Barcode, l.QtyRequired, l.QtyLoaded)).ToList(),
            loading.WarehouseConfirmedAt, loading.DriverConfirmedAt);
    }

    /// <summary>Barcode verification (optional): each scan adds to the loaded quantity.</summary>
    public async Task<LoadingSheetDto> ScanAsync(int tripId, ScanRequest req)
    {
        var loading = await LoadOpenLoadingAsync(tripId);
        var item = await db.Items.FirstOrDefaultAsync(i => i.Barcode == req.Barcode)
                   ?? throw new BusinessException($"Unknown barcode {req.Barcode}.");
        var line = loading.Lines.FirstOrDefault(l => l.ItemId == item.Id)
                   ?? throw new BusinessException($"{item.Name} is not on this trip.");
        if (line.QtyLoaded + req.Quantity > line.QtyRequired)
            throw new BusinessException($"{item.Name}: {line.QtyLoaded + req.Quantity} is more than required ({line.QtyRequired}).");
        line.QtyLoaded += req.Quantity;
        await db.SaveChangesAsync();
        return await GetSheetAsync(tripId);
    }

    /// <summary>Manual count, when barcodes are not used.</summary>
    public async Task<LoadingSheetDto> SetLoadedQtyAsync(int tripId, SetLoadedQtyRequest req)
    {
        var loading = await LoadOpenLoadingAsync(tripId);
        var line = loading.Lines.FirstOrDefault(l => l.ItemId == req.ItemId) ?? throw new NotFoundException("Item on loading sheet");
        if (req.QtyLoaded < 0 || req.QtyLoaded > line.QtyRequired)
            throw new BusinessException($"Loaded quantity must be between 0 and {line.QtyRequired}.");
        line.QtyLoaded = req.QtyLoaded;
        await db.SaveChangesAsync();
        return await GetSheetAsync(tripId);
    }

    public Task<LoadingSheetDto> ConfirmByWarehouseAsync(int tripId) => ConfirmAsync(tripId, byDriver: false);
    public Task<LoadingSheetDto> ConfirmByDriverAsync(int tripId) => ConfirmAsync(tripId, byDriver: true);

    private async Task<LoadingSheetDto> ConfirmAsync(int tripId, bool byDriver)
    {
        var loading = await LoadOpenLoadingAsync(tripId);
        var missing = loading.Lines.Where(l => l.QtyLoaded != l.QtyRequired).ToList();
        if (missing.Count > 0)
            throw new BusinessException($"{missing.Count} item(s) don't match the loading sheet yet.", 409);

        if (byDriver)
        {
            var trip = await db.Trips.FindAsync(tripId);
            if (trip!.DriverId != me.RequireDriverId()) throw new BusinessException("This is not your trip.", 403);
            loading.DriverConfirmedBy = me.UserId;
            loading.DriverConfirmedAt = DateTime.UtcNow;
        }
        else
        {
            loading.WarehouseConfirmedBy = me.UserId;
            loading.WarehouseConfirmedAt = DateTime.UtcNow;
        }

        // Both sides confirmed → trip and invoices become Loaded
        if (loading.WarehouseConfirmedAt is not null && loading.DriverConfirmedAt is not null)
        {
            var trip = await db.Trips.FindAsync(tripId);
            trip!.Status = TripStatus.Loaded;
            var invoices = await db.TripInvoices.Where(t => t.TripId == tripId && t.IsActive).Select(t => t.Invoice!).ToListAsync();
            foreach (var inv in invoices) status.SetStatus(inv, DeliveryStatus.Loaded, me.UserId);
        }
        await db.SaveChangesAsync();
        return await GetSheetAsync(tripId);
    }

    private async Task<LoadingHeader> LoadOpenLoadingAsync(int tripId)
    {
        var trip = await LoadTripAsync(tripId);
        if (trip.Status != TripStatus.Loading) throw new BusinessException($"Trip is {trip.Status}, not Loading.", 409);
        return await db.Loadings.Include(l => l.Lines).FirstAsync(l => l.TripId == tripId);
    }

    private async Task<TripHeader> LoadTripAsync(int tripId)
    {
        var trip = await db.Trips.FirstOrDefaultAsync(t => t.Id == tripId && t.CompanyId == me.CompanyId)
                   ?? throw new NotFoundException("Trip");
        // Drivers may only see their own trips
        if (me.Role == UserRole.Driver && trip.DriverId != me.DriverId)
            throw new BusinessException("This is not your trip.", 403);
        return trip;
    }
}
