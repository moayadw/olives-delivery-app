using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;
using Olives.Api.Dtos;

namespace Olives.Api.Services;

/// <summary>Sections 09, 11, 12 — everything the driver does from the mobile app.</summary>
public class DeliveryService(
    OlivesDbContext db, StatusService status, CurrentUser me,
    IOptions<DeliveryOptions> options, IWebHostEnvironment env, SettlementService settlement)
{
    private static readonly DeliveryStatus[] FinalResults =
        [DeliveryStatus.Delivered, DeliveryStatus.PartiallyDelivered, DeliveryStatus.FailedDelivery, DeliveryStatus.Rescheduled];

    // ---------- Trips ----------
    public async Task<List<TripListItem>> MyTripsAsync(DateOnly? date)
    {
        var driverId = me.RequireDriverId();
        var q = db.Trips.AsNoTracking().Where(t => t.DriverId == driverId && t.Status != TripStatus.Cancelled && t.Status != TripStatus.Draft);
        if (date is not null) q = q.Where(t => t.TripDate == date);
        return await q.OrderBy(t => t.TripDate).ThenBy(t => t.TripNo)
            .Select(t => new TripListItem(t.Id, t.TripNo, t.TripDate, t.Driver!.User!.FullName, t.Vehicle!.PlateNo,
                t.Warehouse!.Name, t.CustomerCount, t.InvoiceCount, t.TotalWeightKg, t.TotalValue, t.Status, t.StartedAt, t.EndedAt))
            .ToListAsync();
    }

    public async Task StartTripAsync(int tripId)
    {
        var trip = await MyTripAsync(tripId);
        if (trip.Status != TripStatus.Loaded)
            throw new BusinessException("The trip can start only after loading is confirmed by the warehouse and you.", 409);
        trip.Status = TripStatus.InProgress;
        trip.StartedAt = DateTime.UtcNow;
        foreach (var inv in await ActiveInvoicesAsync(tripId))
            status.SetStatus(inv, DeliveryStatus.OutForDelivery, me.UserId);
        await db.SaveChangesAsync();
    }

    // ---------- At the customer ----------
    public async Task CheckInAsync(int stopId, CheckInRequest req)
    {
        var stop = await MyStopAsync(stopId);
        var customer = await db.Customers.FindAsync(stop.CustomerId);
        var enforce = options.Value.EnforceCheckInRadius;
        if (req.Latitude is null || req.Longitude is null)
        {
            if (enforce) throw new BusinessException("Your location is required to check in. Turn on GPS and try again.");
        }
        else if (customer?.Latitude is not null && customer.Longitude is not null)
        {
            // Distance is always recorded (useful for the office); it only blocks check-in when the rule is on.
            var distance = Geo.DistanceMeters(req.Latitude.Value, req.Longitude.Value, customer.Latitude.Value, customer.Longitude.Value);
            stop.CheckInDistanceMeters = distance;
            if (enforce && distance > options.Value.AllowedCheckInRadiusMeters)
                throw new BusinessException(
                    $"You are {distance:0} m away from the customer. Allowed: {options.Value.AllowedCheckInRadiusMeters:0} m.", 409);
        }
        stop.CheckInAt = DateTime.UtcNow;
        stop.CheckInLat = req.Latitude;
        stop.CheckInLng = req.Longitude;
        await db.SaveChangesAsync();
    }

    public async Task CheckOutAsync(int stopId)
    {
        var stop = await MyStopAsync(stopId);
        if (stop.CheckInAt is null) throw new BusinessException("Check in first.", 409);
        var invoiceIds = await db.TripInvoices.Where(t => t.StopId == stopId && t.IsActive).Select(t => t.InvoiceId).ToListAsync();
        var done = await db.Transactions.Where(t => t.TripId == stop.TripId && invoiceIds.Contains(t.InvoiceId))
            .Select(t => t.InvoiceId).Distinct().CountAsync();
        if (done < invoiceIds.Count)
            throw new BusinessException("Record a result for every invoice of this customer before leaving.", 409);
        stop.CheckOutAt = DateTime.UtcNow;
        await db.SaveChangesAsync();
    }

    /// <summary>Records one delivery attempt. Safe to call twice with the same ClientRequestId (offline sync).</summary>
    public async Task<RecordDeliveryResponse> RecordDeliveryAsync(RecordDeliveryRequest req)
    {
        // Idempotency: the phone may resend the same record after a lost connection.
        var existing = await db.Transactions.AsNoTracking().FirstOrDefaultAsync(t => t.ClientRequestId == req.ClientRequestId);
        if (existing is not null) return await ExistingResultAsync(existing);

        if (!FinalResults.Contains(req.Result))
            throw new BusinessException("Result must be Delivered, PartiallyDelivered, FailedDelivery or Rescheduled.");

        var driverId = me.RequireDriverId();
        var link = await db.TripInvoices.Include(t => t.Trip)
                       .FirstOrDefaultAsync(t => t.InvoiceId == req.InvoiceId && t.IsActive && t.Trip!.DriverId == driverId)
                   ?? throw new BusinessException("This invoice is not on your active trip.", 403);
        if (link.Trip!.Status != TripStatus.InProgress) throw new BusinessException("Start the trip first.", 409);

        // Rule: no double confirmation of the same invoice on the same trip.
        var earlier = await db.Transactions.AsNoTracking()
            .FirstOrDefaultAsync(t => t.InvoiceId == req.InvoiceId && t.TripId == link.TripId);
        if (earlier is not null)
        {
            // Same request, saved by a parallel call a moment ago → same answer.
            if (earlier.ClientRequestId == req.ClientRequestId) return await ExistingResultAsync(earlier);
            throw new BusinessException("A result was already recorded for this invoice on this trip.", 409);
        }

        var stop = await db.TripStops.FindAsync(link.StopId);
        if (stop!.CheckInAt is null) throw new BusinessException("Check in at the customer first.", 409);

        var invoice = await db.Invoices.Include(i => i.Lines).FirstAsync(i => i.Id == req.InvoiceId);
        var lines = BuildLines(req, invoice);

        var tx = new DeliveryTransaction
        {
            InvoiceId = invoice.Id,
            TripId = link.TripId,
            StopId = link.StopId,
            AttemptNo = await db.Transactions.CountAsync(t => t.InvoiceId == invoice.Id) + 1,
            Result = req.Result,
            FailureReasonId = req.FailureReasonId,
            RescheduledTo = req.RescheduledTo,
            Notes = req.Notes,
            PerformedAt = req.PerformedAt,
            Latitude = req.Latitude,
            Longitude = req.Longitude,
            DriverId = driverId,
            ClientRequestId = req.ClientRequestId,
            Lines = lines,
        };
        db.Transactions.Add(tx);

        // Update the delivery-side quantities on the invoice lines (never prices or totals).
        if (req.Result is DeliveryStatus.Delivered or DeliveryStatus.PartiallyDelivered or DeliveryStatus.FailedDelivery)
        {
            foreach (var l in lines)
            {
                var il = invoice.Lines.First(x => x.Id == l.InvoiceLineId);
                il.QtyDelivered += l.QtyDelivered;
                il.QtyReturned += l.QtyReturned;
                if (l.ReturnReasonId is not null) il.FailureReasonId = l.ReturnReasonId;
            }
        }
        // Rescheduled: goods come back on the truck, but the invoice stays open for a later trip.

        status.SetStatus(invoice, req.Result, me.UserId, req.Notes);
        try
        {
            await db.SaveChangesAsync();   // one SaveChanges = all-or-nothing (attempt, line quantities, history)
        }
        catch (DbUpdateException ex) when (DbErrors.IsUniqueViolation(ex))
        {
            // A parallel request won the race (unique index on ClientRequestId or on InvoiceId + TripId).
            db.ChangeTracker.Clear();
            var winner = await db.Transactions.AsNoTracking().FirstOrDefaultAsync(t => t.ClientRequestId == req.ClientRequestId);
            if (winner is not null) return await ExistingResultAsync(winner);   // same request sent twice → same answer
            throw new BusinessException("A result was already recorded for this invoice on this trip.", 409);
        }
        return new RecordDeliveryResponse(tx.Id, tx.AttemptNo, invoice.DeliveryStatus);
    }

    private async Task<RecordDeliveryResponse> ExistingResultAsync(DeliveryTransaction tx)
    {
        var current = await db.Invoices.Where(i => i.Id == tx.InvoiceId).Select(i => i.DeliveryStatus).FirstAsync();
        return new RecordDeliveryResponse(tx.Id, tx.AttemptNo, current);
    }

    private static List<DeliveryTransactionLine> BuildLines(RecordDeliveryRequest req, InvoiceHeader invoice)
    {
        switch (req.Result)
        {
            case DeliveryStatus.Delivered:
                return invoice.Lines.Select(l => new DeliveryTransactionLine
                    { InvoiceLineId = l.Id, QtyDelivered = l.QtyRemaining }).ToList();

            case DeliveryStatus.FailedDelivery:
                if (req.FailureReasonId is null) throw new BusinessException("A failure reason is required.");
                return invoice.Lines.Select(l => new DeliveryTransactionLine
                    { InvoiceLineId = l.Id, QtyReturned = l.QtyRemaining, ReturnReasonId = req.FailureReasonId }).ToList();

            case DeliveryStatus.Rescheduled:
                if (req.RescheduledTo is null) throw new BusinessException("A new delivery date is required.");
                return invoice.Lines.Select(l => new DeliveryTransactionLine
                    { InvoiceLineId = l.Id, QtyReturned = l.QtyRemaining, ReturnReasonId = req.FailureReasonId }).ToList();

            case DeliveryStatus.PartiallyDelivered:
                var result = new List<DeliveryTransactionLine>();
                foreach (var il in invoice.Lines)
                {
                    var input = req.Lines.FirstOrDefault(x => x.InvoiceLineId == il.Id)
                                ?? throw new BusinessException("Send quantities for every line of the invoice.");
                    if (input.QtyDelivered < 0 || input.QtyReturned < 0)
                        throw new BusinessException("Quantities can't be negative.");
                    // Rule: can't deliver more than assigned; every piece must be delivered or returned.
                    if (input.QtyDelivered + input.QtyReturned != il.QtyRemaining)
                        throw new BusinessException($"Line {il.Id}: delivered + returned must equal {il.QtyRemaining}.");
                    if (input.QtyReturned > 0 && (input.ReturnReasonId ?? req.FailureReasonId) is null)
                        throw new BusinessException($"Line {il.Id}: a return reason is required.");
                    result.Add(new DeliveryTransactionLine
                    {
                        InvoiceLineId = il.Id, QtyDelivered = input.QtyDelivered, QtyReturned = input.QtyReturned,
                        ReturnReasonId = input.ReturnReasonId ?? req.FailureReasonId,
                    });
                }
                if (result.All(r => r.QtyReturned == 0)) throw new BusinessException("Nothing returned — use Delivered.");
                if (result.All(r => r.QtyDelivered == 0)) throw new BusinessException("Nothing delivered — use FailedDelivery.");
                return result;

            default:
                throw new BusinessException("Unsupported result.");
        }
    }

    /// <summary>POD — signature, photos, receiver, time, GPS (section 12).</summary>
    public async Task<ProofDto> SaveProofAsync(int transactionId, string receiverName, DateTime deliveredAt,
        double? lat, double? lng, bool otpVerified, IFormFile? signature, IFormFileCollection photos)
    {
        var tx = await db.Transactions.Include(t => t.Proof).FirstOrDefaultAsync(t => t.Id == transactionId)
                 ?? throw new NotFoundException("Delivery attempt");
        if (tx.DriverId != me.RequireDriverId()) throw new BusinessException("Not your delivery.", 403);
        if (tx.Proof is not null) throw new BusinessException("Proof already saved for this delivery.", 409);
        if (string.IsNullOrWhiteSpace(receiverName)) throw new BusinessException("Receiver name is required.");

        var folder = Path.Combine(env.ContentRootPath, options.Value.ProofStoragePath, transactionId.ToString());
        Directory.CreateDirectory(folder);

        string? signaturePath = null;
        if (signature is not null) signaturePath = await SaveFileAsync(signature, folder, "signature.png");

        var photoPaths = new List<string>();
        var n = 1;
        foreach (var p in photos.Where(f => f.Name == "photos"))
            photoPaths.Add(await SaveFileAsync(p, folder, $"photo{n++}{Path.GetExtension(p.FileName)}"));

        var proof = new DeliveryProof
        {
            TransactionId = transactionId,
            ReceiverName = receiverName.Trim(),
            DeliveredAt = deliveredAt,
            Latitude = lat,
            Longitude = lng,
            SignaturePath = signaturePath,
            PhotoPaths = photoPaths.Count > 0 ? string.Join(';', photoPaths) : null,
            OtpVerified = otpVerified,
        };
        db.Proofs.Add(proof);
        await db.SaveChangesAsync();
        return new ProofDto(proof.Id, transactionId, proof.ReceiverName, proof.DeliveredAt, lat, lng,
            signaturePath is not null, photoPaths.Count, otpVerified);
    }

    public async Task<(string path, string contentType)> GetProofFileAsync(int proofId, string kind, int index = 0)
    {
        var proof = await db.Proofs.FindAsync(proofId) ?? throw new NotFoundException("Proof");
        var relative = kind == "signature"
            ? proof.SignaturePath
            : proof.PhotoPaths?.Split(';').ElementAtOrDefault(index);
        if (relative is null) throw new NotFoundException("File");
        var full = Path.Combine(env.ContentRootPath, relative);
        var type = Path.GetExtension(full).ToLowerInvariant() switch { ".png" => "image/png", _ => "image/jpeg" };
        return (full, type);
    }

    // ---------- Money ----------
    public async Task RecordCollectionAsync(RecordCollectionRequest req)
    {
        if (await db.Collections.AnyAsync(c => c.ClientRequestId == req.ClientRequestId)) return; // already synced

        var driverId = me.RequireDriverId();
        var link = await db.TripInvoices.Include(t => t.Trip)
                       .FirstOrDefaultAsync(t => t.InvoiceId == req.InvoiceId && t.IsActive && t.Trip!.DriverId == driverId)
                   ?? throw new BusinessException("This invoice is not on your active trip.", 403);
        if (req.Amount <= 0) throw new BusinessException("Amount must be more than zero.");
        if (req.Method == PaymentMethod.Cheque && string.IsNullOrWhiteSpace(req.ChequeNo))
            throw new BusinessException("Cheque number is required.");

        try
        {
            await db.InTransactionAsync(async () =>
            {
                // Lock this invoice's row until commit, so parallel collections for the same invoice are checked
                // one after another (otherwise both could pass the "not more than delivered" check).
                var invoice = await db.Invoices
                    .FromSqlInterpolated($"SELECT * FROM DeliveryInvoiceHF WITH (UPDLOCK, ROWLOCK) WHERE Id = {req.InvoiceId}")
                    .Include(i => i.Lines).FirstAsync();

                // The same request may have been saved by a parallel call while we waited for the lock.
                if (await db.Collections.AnyAsync(c => c.ClientRequestId == req.ClientRequestId)) return;

                if (invoice.PaymentType == PaymentMethod.Credit || req.Method == PaymentMethod.Credit)
                    throw new BusinessException("Credit (آجل) invoices are not collected by the driver.");

                var deliveredValue = invoice.Lines.Sum(l => Mapping.ValueOf(l, l.QtyDelivered));
                var alreadyCollected = await db.Collections.Where(c => c.InvoiceId == invoice.Id).SumAsync(c => c.Amount);
                if (alreadyCollected + req.Amount > deliveredValue)
                    throw new BusinessException($"Collection is more than the delivered value ({deliveredValue:0.###}).");

                var txId = await db.Transactions.Where(t => t.InvoiceId == invoice.Id && t.TripId == link.TripId)
                    .Select(t => (int?)t.Id).FirstOrDefaultAsync();

                db.Collections.Add(new Collection
                {
                    InvoiceId = invoice.Id, TripId = link.TripId, TransactionId = txId, Method = req.Method, Amount = req.Amount,
                    ChequeNo = req.ChequeNo, ChequeDueDate = req.ChequeDueDate, TransferRef = req.TransferRef,
                    CollectedAt = req.CollectedAt, ClientRequestId = req.ClientRequestId,
                });
                var total = alreadyCollected + req.Amount;
                invoice.PaymentStatus = total >= deliveredValue ? PaymentStatus.Collected : PaymentStatus.PartiallyCollected;
                await db.SaveChangesAsync();
            });
        }
        catch (DbUpdateException ex) when (DbErrors.IsUniqueViolation(ex))
        {
            // Same ClientRequestId saved by a parallel request (unique index) — it's already recorded, nothing to do.
        }
    }

    // ---------- End of trip ----------
    public async Task<SettlementDto> EndTripAsync(int tripId)
    {
        var trip = await MyTripAsync(tripId);
          // The phone may resend "end trip" after a lost response: return the settlement instead of an error.
        if (trip.Status == TripStatus.Settling) return await settlement.BuildAsync(tripId);
        if (trip.Status == TripStatus.Settling) return await settlement.BuildAsync(tripId);
        if (trip.Status != TripStatus.InProgress) throw new BusinessException("Trip is not in progress.", 409);

        var invoiceIds = await db.TripInvoices.Where(t => t.TripId == tripId && t.IsActive).Select(t => t.InvoiceId).ToListAsync();
        var withResult = await db.Transactions.Where(t => t.TripId == tripId).Select(t => t.InvoiceId).Distinct().ToListAsync();
        var missing = invoiceIds.Except(withResult).Count();
        if (missing > 0)
            throw new BusinessException($"{missing} invoice(s) have no result yet. Record delivered, partial, failed or rescheduled.", 409);

        // One transaction: if building the settlement fails, the trip stays InProgress.
        return await db.InTransactionAsync(async () =>
        {
            trip.Status = TripStatus.Settling;
            trip.EndedAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            return await settlement.BuildAsync(tripId);
        });
    }

    // ---------- Live tracking ----------
    public async Task LogGpsAsync(GpsBatchRequest req)
    {
        var driverId = me.RequireDriverId();
        var activeTripId = await db.Trips.Where(t => t.DriverId == driverId && t.Status == TripStatus.InProgress)
            .Select(t => (int?)t.Id).FirstOrDefaultAsync();
        db.GpsLogs.AddRange(req.Points.Select(p => new GpsLog
        {
            DriverId = driverId, TripId = activeTripId, Latitude = p.Latitude, Longitude = p.Longitude,
            SpeedKmh = p.SpeedKmh, RecordedAt = p.RecordedAt,
        }));
        await db.SaveChangesAsync();
    }

    // ---------- Helpers ----------
    private async Task<TripHeader> MyTripAsync(int tripId)
    {
        var driverId = me.RequireDriverId();
        return await db.Trips.FirstOrDefaultAsync(t => t.Id == tripId && t.DriverId == driverId)
               ?? throw new NotFoundException("Trip");
    }

    private async Task<TripStop> MyStopAsync(int stopId)
    {
        var driverId = me.RequireDriverId();
        var stop = await db.TripStops.FirstOrDefaultAsync(s => s.Id == stopId) ?? throw new NotFoundException("Stop");
        var trip = await db.Trips.FirstAsync(t => t.Id == stop.TripId);
        if (trip.DriverId != driverId) throw new BusinessException("Not your trip.", 403);
        if (trip.Status != TripStatus.InProgress) throw new BusinessException("Start the trip first.", 409);
        return stop;
    }

    private Task<List<InvoiceHeader>> ActiveInvoicesAsync(int tripId) =>
        db.TripInvoices.Where(t => t.TripId == tripId && t.IsActive).Select(t => t.Invoice!).ToListAsync();

    private async Task<string> SaveFileAsync(IFormFile file, string folder, string name)
    {
        if (file.Length > 10 * 1024 * 1024) throw new BusinessException("File too large (max 10 MB).");
        var full = Path.Combine(folder, name);
        await using var stream = File.Create(full);
        await file.CopyToAsync(stream);
        return Path.GetRelativePath(env.ContentRootPath, full);
    }
}
