namespace Olives.Api.Domain;

/// <summary>Section 10 of the analysis document. IDs match the document.</summary>
public enum DeliveryStatus
{
    Pending = 1,
    Assigned = 2,
    Preparing = 3,
    Loaded = 4,
    OutForDelivery = 5,
    Delivered = 6,
    PartiallyDelivered = 7,
    FailedDelivery = 8,
    Rescheduled = 9,
    Returned = 10,
    Cancelled = 11,
}

/// <summary>Kept separate from DeliveryStatus (note under section 10).</summary>
public enum PaymentStatus
{
    NotCollected = 1,
    PartiallyCollected = 2,
    Collected = 3,
    Credit = 4,          // آجل — nothing to collect now
}

/// <summary>Kept separate from DeliveryStatus (note under section 10).</summary>
public enum ErpSyncStatus
{
    NotReady = 1,        // delivery not finished yet
    Pending = 2,         // ready to send
    Sent = 3,
    Failed = 4,          // will be retried
}

public enum TripStatus
{
    Draft = 1,
    Assigned = 2,
    Loading = 3,
    Loaded = 4,
    InProgress = 5,
    Settling = 6,        // driver back, waiting for warehouse + accountant
    Closed = 7,
    Cancelled = 8,
}

public enum PaymentMethod
{
    Cash = 1,
    Cheque = 2,
    Transfer = 3,
    Credit = 4,
}

public enum UserRole
{
    Admin = 1,
    Dispatcher = 2,
    Warehouse = 3,
    Accountant = 4,
    Driver = 5,
    Manager = 6,
}

public enum AssignmentMethod
{
    Manual = 1,
    Automatic = 2,       // by zone — Phase 1 stub
    Smart = 3,           // VRP optimisation — Phase 5
}

public enum FailureReasonType
{
    Rejection = 1,
    Postponement = 2,
    Return = 3,
}
