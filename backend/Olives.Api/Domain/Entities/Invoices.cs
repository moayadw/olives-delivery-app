namespace Olives.Api.Domain.Entities;

// Section 05 — DeliveryInvoiceHF / DF.
// Rule (section 19): the original financial data from the ERP is never edited here.
// Only the delivery-side fields (statuses, delivered/returned quantities) change.

public class InvoiceHeader : Entity
{
    public int CompanyId { get; set; }
    public string ErpInvoiceNo { get; set; } = "";
    public DateTime InvoiceDate { get; set; }
    public int CustomerId { get; set; }
    public Customer? Customer { get; set; }
    public string DeliveryAddress { get; set; } = "";
    public decimal TotalValue { get; set; }
    public PaymentMethod PaymentType { get; set; }
    public DateTime? RequiredDeliveryDate { get; set; }
    public int WarehouseId { get; set; }
    public Warehouse? Warehouse { get; set; }
    public int Priority { get; set; }              // 1 = highest
    public decimal TotalWeightKg { get; set; }
    public decimal TotalVolumeM3 { get; set; }

    // Three separate statuses (note under section 10)
    public DeliveryStatus DeliveryStatus { get; set; } = DeliveryStatus.Pending;
    public PaymentStatus PaymentStatus { get; set; } = PaymentStatus.NotCollected;
    public ErpSyncStatus ErpSyncStatus { get; set; } = ErpSyncStatus.NotReady;

    public DateTime ImportedAt { get; set; } = DateTime.UtcNow;
    public List<InvoiceLine> Lines { get; set; } = new();
}

public class InvoiceLine : Entity
{
    public int InvoiceId { get; set; }
    public InvoiceHeader? Invoice { get; set; }
    public int ItemId { get; set; }
    public Item? Item { get; set; }
    public string Unit { get; set; } = "";
    public decimal QtyOrdered { get; set; }
    public decimal QtyDelivered { get; set; }
    public decimal QtyReturned { get; set; }
    public decimal UnitPrice { get; set; }
    public decimal TaxAmount { get; set; }
    public decimal WeightKg { get; set; }
    public decimal VolumeM3 { get; set; }
    public int? FailureReasonId { get; set; }
    public string? BatchNo { get; set; }          // رقم التشغيلة

    public decimal QtyRemaining => QtyOrdered - QtyDelivered - QtyReturned;
}

/// <summary>DeliveryStatusHistory — every status change is kept.</summary>
public class StatusHistory : Entity
{
    public int InvoiceId { get; set; }
    public DeliveryStatus? FromStatus { get; set; }
    public DeliveryStatus ToStatus { get; set; }
    public int? ChangedByUserId { get; set; }
    public string? Note { get; set; }
}
