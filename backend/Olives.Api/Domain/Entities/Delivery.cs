namespace Olives.Api.Domain.Entities;

// Sections 11, 12, 14 — DeliveryTransactionsHF / DF, DeliveryProof,
// DeliveryCollections, DeliverySettlementHF / DF.
// Rule: every attempt is saved; earlier results are never overwritten.

/// <summary>DeliveryTransactionsHF — one delivery attempt of one invoice.</summary>
public class DeliveryTransaction : Entity
{
    public int InvoiceId { get; set; }
    public InvoiceHeader? Invoice { get; set; }
    public int TripId { get; set; }
    public int StopId { get; set; }
    public int AttemptNo { get; set; }
    public DeliveryStatus Result { get; set; }
    public int? FailureReasonId { get; set; }
    public FailureReason? FailureReason { get; set; }
    public DateTime? RescheduledTo { get; set; }
    public string? Notes { get; set; }
    public DateTime PerformedAt { get; set; }
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }
    public int DriverId { get; set; }

    /// <summary>Generated on the phone. Prevents the same offline record from being saved twice.</summary>
    public Guid ClientRequestId { get; set; }

    public List<DeliveryTransactionLine> Lines { get; set; } = new();
    public DeliveryProof? Proof { get; set; }
}

/// <summary>DeliveryTransactionsDF — quantities per invoice line in this attempt.</summary>
public class DeliveryTransactionLine : Entity
{
    public int TransactionId { get; set; }
    public int InvoiceLineId { get; set; }
    public decimal QtyDelivered { get; set; }
    public decimal QtyReturned { get; set; }
    public int? ReturnReasonId { get; set; }
}

/// <summary>DeliveryProof — POD (section 12).</summary>
public class DeliveryProof : Entity
{
    public int TransactionId { get; set; }
    public string ReceiverName { get; set; } = "";
    public DateTime DeliveredAt { get; set; }
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }
    public string? SignaturePath { get; set; }
    /// <summary>Semicolon-separated file paths.</summary>
    public string? PhotoPaths { get; set; }
    public bool OtpVerified { get; set; }
}

/// <summary>DeliveryCollections</summary>
public class Collection : Entity
{
    public int InvoiceId { get; set; }
    public int TripId { get; set; }
    public int? TransactionId { get; set; }
    public PaymentMethod Method { get; set; }
    public decimal Amount { get; set; }
    public string? ChequeNo { get; set; }
    public DateOnly? ChequeDueDate { get; set; }
    public string? TransferRef { get; set; }
    public DateTime CollectedAt { get; set; }
    public Guid ClientRequestId { get; set; }
}

/// <summary>DeliverySettlementHF — section 14. The trip closes only when difference = 0 and both confirm.</summary>
public class SettlementHeader : Entity
{
    public int TripId { get; set; }
    public TripHeader? Trip { get; set; }
    public decimal LoadedValue { get; set; }
    public decimal DeliveredValue { get; set; }
    public decimal ReturnedValue { get; set; }
    public decimal CreditSales { get; set; }
    public decimal RequiredCollection { get; set; }
    public decimal CollectedAmount { get; set; }
    public decimal Difference { get; set; }
    public int? WarehouseConfirmedBy { get; set; }
    public DateTime? WarehouseConfirmedAt { get; set; }
    public int? AccountantConfirmedBy { get; set; }
    public DateTime? AccountantConfirmedAt { get; set; }
    public List<SettlementLine> Lines { get; set; } = new();
}

/// <summary>DeliverySettlementDF — returned goods expected vs actually received by the warehouse.</summary>
public class SettlementLine : Entity
{
    public int SettlementId { get; set; }
    public int ItemId { get; set; }
    public Item? Item { get; set; }
    public decimal QtyExpectedBack { get; set; }
    public decimal QtyReceivedBack { get; set; }
}
