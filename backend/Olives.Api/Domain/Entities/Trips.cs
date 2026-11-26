namespace Olives.Api.Domain.Entities;

// Sections 07 & 08 — DeliveryTripsHF / DF, DeliveryTripStops, DeliveryLoadingHF / DF.
// Relationship: Trip (1) → Stops (N) → Invoices (N) → Lines (N) → Attempts

public class TripHeader : Entity
{
    public int CompanyId { get; set; }
    public string TripNo { get; set; } = "";
    public DateOnly TripDate { get; set; }

    // Trip definition (تعريف الرحلة)
    public int DriverId { get; set; }
    public Driver? Driver { get; set; }
    public int VehicleId { get; set; }
    public Vehicle? Vehicle { get; set; }
    public int WarehouseId { get; set; }
    public Warehouse? Warehouse { get; set; }
    public AssignmentMethod AssignmentMethod { get; set; } = AssignmentMethod.Manual;

    // Totals (الإجماليات) — calculated by the system, never typed
    public int CustomerCount { get; set; }
    public int InvoiceCount { get; set; }
    public decimal TotalWeightKg { get; set; }
    public decimal TotalVolumeM3 { get; set; }
    public decimal TotalValue { get; set; }

    // Execution (التنفيذ)
    public DateTime? StartedAt { get; set; }
    public DateTime? EndedAt { get; set; }
    public TripStatus Status { get; set; } = TripStatus.Draft;

    public int CreatedByUserId { get; set; }
    public List<TripStop> Stops { get; set; } = new();
    public List<TripInvoice> Invoices { get; set; } = new();
}

/// <summary>DeliveryTripsDF — invoices assigned to a trip.</summary>
public class TripInvoice : Entity
{
    public int TripId { get; set; }
    public TripHeader? Trip { get; set; }
    public int InvoiceId { get; set; }
    public InvoiceHeader? Invoice { get; set; }
    public int StopId { get; set; }
    public TripStop? Stop { get; set; }
    /// <summary>False once the invoice is removed or re-assigned. History is kept, never deleted.</summary>
    public bool IsActive { get; set; } = true;
}

/// <summary>DeliveryTripStops — one visit to one customer, in order.</summary>
public class TripStop : Entity
{
    public int TripId { get; set; }
    public int CustomerId { get; set; }
    public Customer? Customer { get; set; }
    public int Sequence { get; set; }
    public DateTime? CheckInAt { get; set; }
    public double? CheckInLat { get; set; }
    public double? CheckInLng { get; set; }
    public double? CheckInDistanceMeters { get; set; }
    public DateTime? CheckOutAt { get; set; }
}

/// <summary>DeliveryLoadingHF — the combined loading sheet of a trip.</summary>
public class LoadingHeader : Entity
{
    public int TripId { get; set; }
    public TripHeader? Trip { get; set; }
    public int? WarehouseConfirmedBy { get; set; }
    public DateTime? WarehouseConfirmedAt { get; set; }
    public int? DriverConfirmedBy { get; set; }
    public DateTime? DriverConfirmedAt { get; set; }
    public List<LoadingLine> Lines { get; set; } = new();
}

/// <summary>DeliveryLoadingDF — one row per item, summed across all invoices.</summary>
public class LoadingLine : Entity
{
    public int LoadingId { get; set; }
    public int ItemId { get; set; }
    public Item? Item { get; set; }
    public decimal QtyRequired { get; set; }
    /// <summary>Counted by barcode scans or entered manually.</summary>
    public decimal QtyLoaded { get; set; }
}
