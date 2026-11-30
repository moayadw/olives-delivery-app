using Microsoft.EntityFrameworkCore;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;
using Olives.Api.Dtos;

namespace Olives.Api.Services;

/// <summary>Sections 06 & 07 — assigning invoices and managing trips.</summary>
public class TripService(OlivesDbContext db, StatusService status, CurrentUser me)
{
    private static readonly DeliveryStatus[] Assignable = [DeliveryStatus.Pending, DeliveryStatus.Rescheduled];
    private static readonly TripStatus[] Editable = [TripStatus.Draft, TripStatus.Assigned];

    // ---------- Manual assignment (Phase 1) ----------
    public async Task<TripDetail> CreateAsync(CreateTripRequest req)
    {
        if (req.InvoiceIds.Count == 0) throw new BusinessException("Select at least one invoice.");
        await EnsureExists<Driver>(req.DriverId, "Driver");
        var vehicle = await db.Vehicles.FindAsync(req.VehicleId) ?? throw new NotFoundException("Vehicle");
        if (!vehicle.IsActive) throw new BusinessException("This vehicle is not active.");
        await EnsureExists<Warehouse>(req.WarehouseId, "Warehouse");

        // One transaction: if any invoice is rejected, no trip, stop or assignment is left behind.
        var tripId = await AtomicAsync(async () =>
        {
            var trip = new TripHeader
            {
                CompanyId = me.CompanyId,
                TripNo = await NextTripNoAsync(req.TripDate),
                TripDate = req.TripDate,
                DriverId = req.DriverId,
                VehicleId = req.VehicleId,
                WarehouseId = req.WarehouseId,
                AssignmentMethod = AssignmentMethod.Manual,
                Status = TripStatus.Assigned,
                CreatedByUserId = me.UserId,
            };
            db.Trips.Add(trip);
            await db.SaveChangesAsync();

            await AddInvoicesInternalAsync(trip, req.InvoiceIds);
            await RecalculateAsync(trip.Id);
            status.Audit(me.UserId, "CreateTrip", nameof(TripHeader), trip.Id, req);
            await db.SaveChangesAsync();
            return trip.Id;
        });
        return await GetAsync(tripId);
    }

    public async Task<TripDetail> AddInvoicesAsync(int tripId, AddInvoicesRequest req)
    {
        await AtomicAsync(async () =>
        {
            var trip = await LoadEditableTripAsync(tripId);
            await AddInvoicesInternalAsync(trip, req.InvoiceIds);
            await RecalculateAsync(tripId);
            await db.SaveChangesAsync();
            return true;
        });
        return await GetAsync(tripId);
    }

    public async Task<TripDetail> RemoveInvoiceAsync(int tripId, int invoiceId)
    {
        await AtomicAsync(async () =>
        {
            await LoadEditableTripAsync(tripId);
            var link = await db.TripInvoices.Include(t => t.Invoice)
                           .FirstOrDefaultAsync(t => t.TripId == tripId && t.InvoiceId == invoiceId && t.IsActive)
                       ?? throw new NotFoundException("Invoice on this trip");
            link.IsActive = false;                      // keep history, never delete
            status.SetStatus(link.Invoice!, DeliveryStatus.Pending, me.UserId, $"Removed from trip {tripId}");

            // Drop the stop if it has no more active invoices
            var stopHasOthers = await db.TripInvoices.AnyAsync(t => t.StopId == link.StopId && t.IsActive && t.Id != link.Id);
            if (!stopHasOthers)
            {
                var stop = await db.TripStops.FindAsync(link.StopId);
                if (stop is not null) stop.Sequence = 0;    // 0 = hidden/unused stop
            }
            await db.SaveChangesAsync();
            await RecalculateAsync(tripId);
            await db.SaveChangesAsync();
            return true;
        });
        return await GetAsync(tripId);
    }

    /// <summary>
    /// Runs a multi-step trip change in one transaction. If a parallel request breaks a unique index
    /// (same invoice put on two trips at once, or the same trip number), the whole change is rolled back
    /// and the user gets a clear 409 instead of a server error.
    /// </summary>
    private async Task<T> AtomicAsync<T>(Func<Task<T>> work)
    {
        try
        {
            return await db.InTransactionAsync(work);
        }
        catch (DbUpdateException ex) when (DbErrors.IsUniqueViolation(ex))
        {
            db.ChangeTracker.Clear();
            throw new BusinessException("Another user changed these invoices or trips at the same time. Refresh and try again.", 409);
        }
    }

    /// <summary>The dispatcher sets the order of customer visits.</summary>
    public async Task<TripDetail> ReorderStopsAsync(int tripId, ReorderStopsRequest req)
    {
        await LoadEditableTripAsync(tripId);
        var stops = await db.TripStops.Where(s => s.TripId == tripId && s.Sequence > 0).ToListAsync();
        if (stops.Count != req.StopIdsInOrder.Count || stops.Any(s => !req.StopIdsInOrder.Contains(s.Id)))
            throw new BusinessException("Send every stop of the trip exactly once.");
        for (var i = 0; i < req.StopIdsInOrder.Count; i++)
            stops.First(s => s.Id == req.StopIdsInOrder[i]).Sequence = i + 1;
        await db.SaveChangesAsync();
        return await GetAsync(tripId);
    }

    public async Task CancelAsync(int tripId)
    {
        var trip = await LoadEditableTripAsync(tripId);
        var links = await db.TripInvoices.Include(t => t.Invoice).Where(t => t.TripId == tripId && t.IsActive).ToListAsync();
        foreach (var l in links)
        {
            l.IsActive = false;
            status.SetStatus(l.Invoice!, DeliveryStatus.Pending, me.UserId, $"Trip {trip.TripNo} cancelled");
        }
        trip.Status = TripStatus.Cancelled;
        status.Audit(me.UserId, "CancelTrip", nameof(TripHeader), tripId);
        await db.SaveChangesAsync();
    }

    // ---------- Automatic assignment by zone (section 06) ----------
    /// <summary>Groups pending invoices by the customer's zone and creates one trip per zone driver.</summary>
    public async Task<List<TripDetail>> AutoAssignByZoneAsync(AutoAssignRequest req)
    {
        var pending = await db.Invoices
            .Include(i => i.Customer).ThenInclude(c => c!.Zone)
            .Where(i => i.CompanyId == me.CompanyId && i.WarehouseId == req.WarehouseId && Assignable.Contains(i.DeliveryStatus))
            .Where(i => !db.TripInvoices.Any(t => t.InvoiceId == i.Id && t.IsActive))
            .ToListAsync();

        var vehicles = await db.Vehicles.Where(v => v.CompanyId == me.CompanyId && v.IsActive).OrderByDescending(v => v.MaxWeightKg).ToListAsync();
        var result = new List<TripDetail>();
        var vehicleIndex = 0;

        foreach (var group in pending.Where(i => i.Customer?.Zone?.DefaultDriverId != null)
                                     .GroupBy(i => i.Customer!.Zone!.DefaultDriverId!.Value))
        {
            if (vehicleIndex >= vehicles.Count) break; // TODO: report invoices left unassigned
            var created = await CreateAsync(new CreateTripRequest(
                req.TripDate, group.Key, vehicles[vehicleIndex++].Id, req.WarehouseId,
                group.OrderBy(i => i.Priority).Select(i => i.Id).ToList()));
            var trip = await db.Trips.FindAsync(created.Trip.Id);
            trip!.AssignmentMethod = AssignmentMethod.Automatic;
            await db.SaveChangesAsync();
            result.Add(created);
        }
        return result;
    }

    // Smart assignment (Phase 5) is a Vehicle Routing Problem — e.g. Google OR-Tools — not implemented yet.

    // ---------- Queries ----------
    public async Task<List<TripListItem>> ListAsync(DateOnly? date, TripStatus? tripStatus, int? driverId)
    {
        var q = db.Trips.AsNoTracking().Where(t => t.CompanyId == me.CompanyId);
        if (date is not null) q = q.Where(t => t.TripDate == date);
        if (tripStatus is not null) q = q.Where(t => t.Status == tripStatus);
        if (driverId is not null) q = q.Where(t => t.DriverId == driverId);
        return await q.OrderByDescending(t => t.TripDate).ThenBy(t => t.TripNo).Select(ToListItemExpr()).ToListAsync();
    }

    public async Task<TripDetail> GetAsync(int tripId)
    {
        var trip = await db.Trips.AsNoTracking().Where(t => t.Id == tripId && t.CompanyId == me.CompanyId)
                       .Select(ToListItemExpr()).FirstOrDefaultAsync()
                   ?? throw new NotFoundException("Trip");

        var stops = await db.TripStops.AsNoTracking().Include(s => s.Customer).ThenInclude(c => c!.Zone)
            .Where(s => s.TripId == tripId && s.Sequence > 0).OrderBy(s => s.Sequence).ToListAsync();
        var links = await db.TripInvoices.AsNoTracking()
            .Include(t => t.Invoice).ThenInclude(i => i!.Lines).ThenInclude(l => l.Item)
            .Where(t => t.TripId == tripId && t.IsActive).ToListAsync();

        var stopDtos = stops.Select(s => new TripStopDto(
            s.Id, s.Sequence, Mapping.ToDto(s.Customer!), s.CheckInAt, s.CheckOutAt,
            links.Where(l => l.StopId == s.Id).Select(l => new TripInvoiceDto(
                l.InvoiceId, l.Invoice!.ErpInvoiceNo, l.Invoice.TotalValue, l.Invoice.PaymentType,
                l.Invoice.DeliveryStatus, l.Invoice.PaymentStatus,
                l.Invoice.Lines.Select(Mapping.ToDto).ToList())).ToList())).ToList();

        return new TripDetail(trip, stopDtos, await WarningsAsync(tripId));
    }

    // ---------- Internals ----------
    private async Task AddInvoicesInternalAsync(TripHeader trip, List<int> invoiceIds)
    {
        var invoices = await db.Invoices.Where(i => invoiceIds.Contains(i.Id) && i.CompanyId == me.CompanyId).ToListAsync();
        if (invoices.Count != invoiceIds.Distinct().Count()) throw new NotFoundException("One or more invoices");

        foreach (var inv in invoices)
        {
            // Rule: an invoice can't be on two active trips.
            if (await db.TripInvoices.AnyAsync(t => t.InvoiceId == inv.Id && t.IsActive))
                throw new BusinessException($"Invoice {inv.ErpInvoiceNo} is already on an active trip.", 409);
            if (!Assignable.Contains(inv.DeliveryStatus))
                throw new BusinessException($"Invoice {inv.ErpInvoiceNo} is {inv.DeliveryStatus} and can't be assigned.", 409);
            if (inv.WarehouseId != trip.WarehouseId)
                throw new BusinessException($"Invoice {inv.ErpInvoiceNo} belongs to another warehouse.");

            // One stop per customer — several invoices of the same customer share one visit.
            var stop = await db.TripStops.FirstOrDefaultAsync(s => s.TripId == trip.Id && s.CustomerId == inv.CustomerId);
            if (stop is null)
            {
                var maxSeq = await db.TripStops.Where(s => s.TripId == trip.Id).MaxAsync(s => (int?)s.Sequence) ?? 0;
                stop = new TripStop { TripId = trip.Id, CustomerId = inv.CustomerId, Sequence = maxSeq + 1 };
                db.TripStops.Add(stop);
                await db.SaveChangesAsync();
            }
            else if (stop.Sequence == 0)
            {
                stop.Sequence = (await db.TripStops.Where(s => s.TripId == trip.Id).MaxAsync(s => (int?)s.Sequence) ?? 0) + 1;
            }

            db.TripInvoices.Add(new TripInvoice { TripId = trip.Id, InvoiceId = inv.Id, StopId = stop.Id });
            status.SetStatus(inv, DeliveryStatus.Assigned, me.UserId, $"Assigned to trip {trip.TripNo}");
        }
        await db.SaveChangesAsync();
    }

    /// <summary>Trip totals are always calculated, never typed (section 07).</summary>
    public async Task RecalculateAsync(int tripId)
    {
        var trip = await db.Trips.FindAsync(tripId) ?? throw new NotFoundException("Trip");
        var invoices = await db.Invoices.Include(i => i.Lines)
            .Where(i => db.TripInvoices.Any(t => t.TripId == tripId && t.IsActive && t.InvoiceId == i.Id))
            .ToListAsync();
        trip.InvoiceCount = invoices.Count;
        trip.CustomerCount = invoices.Select(i => i.CustomerId).Distinct().Count();
        // Only what is still to deliver (a redelivered invoice carries just its returned items).
        trip.TotalWeightKg = invoices.Sum(i => Mapping.Remaining(i, i.TotalWeightKg, l => l.WeightKg));
        trip.TotalVolumeM3 = invoices.Sum(i => Mapping.Remaining(i, i.TotalVolumeM3, l => l.VolumeM3));
        trip.TotalValue = invoices.Sum(i => Mapping.Remaining(i, i.TotalValue, l => Mapping.ValueOf(l, l.QtyOrdered)));
    }

    private async Task<List<string>> WarningsAsync(int tripId)
    {
        var w = new List<string>();
        var t = await db.Trips.AsNoTracking().Include(x => x.Vehicle).FirstAsync(x => x.Id == tripId);
        if (t.TotalWeightKg > t.Vehicle!.MaxWeightKg)
            w.Add($"Total weight {t.TotalWeightKg:0.#} kg is over the vehicle capacity {t.Vehicle.MaxWeightKg:0.#} kg.");
        if (t.TotalVolumeM3 > t.Vehicle.MaxVolumeM3)
            w.Add($"Total volume {t.TotalVolumeM3:0.###} m³ is over the vehicle capacity {t.Vehicle.MaxVolumeM3:0.###} m³.");
        var otherTripsSameDay = await db.Trips.CountAsync(x => x.DriverId == t.DriverId && x.TripDate == t.TripDate &&
                                                               x.Id != t.Id && x.Status != TripStatus.Cancelled);
        if (otherTripsSameDay > 0) w.Add($"This driver has {otherTripsSameDay} other trip(s) on the same day.");
        // TODO: check customer delivery windows against the planned route.
        return w;
    }

    private async Task<TripHeader> LoadEditableTripAsync(int tripId)
    {
        var trip = await db.Trips.FirstOrDefaultAsync(t => t.Id == tripId && t.CompanyId == me.CompanyId)
                   ?? throw new NotFoundException("Trip");
        if (!Editable.Contains(trip.Status))
            throw new BusinessException($"Trip is {trip.Status}; it can only be changed before loading starts.", 409);
        return trip;
    }

    private async Task<string> NextTripNoAsync(DateOnly date)
    {
        var prefix = $"TR-{date:yyyyMMdd}-";
        var count = await db.Trips.CountAsync(t => t.TripNo.StartsWith(prefix));
        return $"{prefix}{count + 1:000}";
    }

    private async Task EnsureExists<T>(int id, string name) where T : Entity
    {
        if (!await db.Set<T>().AnyAsync(x => x.Id == id)) throw new NotFoundException(name);
    }

    private static System.Linq.Expressions.Expression<Func<TripHeader, TripListItem>> ToListItemExpr() => t =>
        new TripListItem(t.Id, t.TripNo, t.TripDate, t.Driver!.User!.FullName, t.Vehicle!.PlateNo, t.Warehouse!.Name,
            t.CustomerCount, t.InvoiceCount, t.TotalWeightKg, t.TotalValue, t.Status, t.StartedAt, t.EndedAt);
}
