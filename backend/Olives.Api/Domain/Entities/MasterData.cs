namespace Olives.Api.Domain.Entities;

// Section 04 — master data. Most of it is imported from the ERP.

public abstract class Entity
{
    public int Id { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

public class Company : Entity
{
    public string Name { get; set; } = "";
}

public class Branch : Entity
{
    public int CompanyId { get; set; }
    public Company? Company { get; set; }
    public string Name { get; set; } = "";
}

public class Warehouse : Entity
{
    public int BranchId { get; set; }
    public Branch? Branch { get; set; }
    public string ErpCode { get; set; } = "";
    public string Name { get; set; } = "";
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }
}

public class Zone : Entity
{
    public int CompanyId { get; set; }
    public string Name { get; set; } = "";
    /// <summary>Driver responsible for this zone — used by automatic assignment.</summary>
    public int? DefaultDriverId { get; set; }
    public Driver? DefaultDriver { get; set; }
}

public class Customer : Entity
{
    public int CompanyId { get; set; }
    public string ErpCode { get; set; } = "";
    public string Name { get; set; } = "";
    public string Phone { get; set; } = "";
    public string Address { get; set; } = "";
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }
    public int? ZoneId { get; set; }
    public Zone? Zone { get; set; }
    public List<CustomerDeliveryWindow> DeliveryWindows { get; set; } = new();
}

/// <summary>Allowed delivery periods per customer (أوقات التسليم).</summary>
public class CustomerDeliveryWindow : Entity
{
    public int CustomerId { get; set; }
    public DayOfWeek Day { get; set; }
    public TimeOnly From { get; set; }
    public TimeOnly To { get; set; }
}

public class Item : Entity
{
    public string ErpCode { get; set; } = "";
    public string Name { get; set; } = "";
    public string Unit { get; set; } = "";
    public decimal UnitWeightKg { get; set; }
    public decimal UnitVolumeM3 { get; set; }
    public string? Barcode { get; set; }
}

/// <summary>DeliveryVehicles</summary>
public class Vehicle : Entity
{
    public int CompanyId { get; set; }
    public string PlateNo { get; set; } = "";
    public decimal MaxWeightKg { get; set; }
    public decimal MaxVolumeM3 { get; set; }
    public bool IsActive { get; set; } = true;
}

/// <summary>المندوب — delivery driver profile, linked to a login user.</summary>
public class Driver : Entity
{
    public int UserId { get; set; }
    public AppUser? User { get; set; }
    public string NationalIdRef { get; set; } = "";
    public string Phone { get; set; } = "";
    public bool IsActive { get; set; } = true;
}

/// <summary>DeliveryFailureReasons</summary>
public class FailureReason : Entity
{
    public string Code { get; set; } = "";
    public string NameAr { get; set; } = "";
    public string NameEn { get; set; } = "";
    public FailureReasonType Type { get; set; }
}

public class AppUser : Entity
{
    public int CompanyId { get; set; }
    public string Username { get; set; } = "";
    public string PasswordHash { get; set; } = "";
    public string FullName { get; set; } = "";
    public UserRole Role { get; set; }
    /// <summary>Null = all warehouses of the company.</summary>
    public int? WarehouseId { get; set; }
    public bool IsActive { get; set; } = true;
}
