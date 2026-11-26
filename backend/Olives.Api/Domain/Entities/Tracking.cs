namespace Olives.Api.Domain.Entities;

/// <summary>DeliveryGPSLog — live tracking points sent by the driver app.</summary>
public class GpsLog : Entity
{
    public int DriverId { get; set; }
    public int? TripId { get; set; }
    public double Latitude { get; set; }
    public double Longitude { get; set; }
    public double? SpeedKmh { get; set; }
    public DateTime RecordedAt { get; set; }
}

/// <summary>DeliveryIntegrationLog — every request/response with the ERP (section 17).</summary>
public class IntegrationLog : Entity
{
    public string Direction { get; set; } = "";       // "ERP→Olives" or "Olives→ERP"
    public string Operation { get; set; } = "";
    public string? EntityRef { get; set; }
    public string IdempotencyKey { get; set; } = "";
    public string? RequestBody { get; set; }
    public string? ResponseBody { get; set; }
    public bool Success { get; set; }
    public int AttemptNo { get; set; }
    public string? Error { get; set; }
}

/// <summary>Audit Log (section 19).</summary>
public class AuditLog : Entity
{
    public int? UserId { get; set; }
    public string Action { get; set; } = "";
    public string EntityName { get; set; } = "";
    public string EntityId { get; set; } = "";
    public string? Details { get; set; }
}
