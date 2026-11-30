using System.Security.Claims;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Olives.Api.Domain;

namespace Olives.Api.Common;

/// <summary>Thrown when a business rule is broken. Returned to the client as 400/409 with a clear message.</summary>
public class BusinessException(string message, int statusCode = 400) : Exception(message)
{
    public int StatusCode { get; } = statusCode;
}

public class NotFoundException(string what) : BusinessException($"{what} not found.", 404);

public class BusinessExceptionMiddleware(RequestDelegate next)
{
    public async Task Invoke(HttpContext ctx)
    {
        try
        {
            await next(ctx);
        }
        catch (BusinessException ex)
        {
            ctx.Response.StatusCode = ex.StatusCode;
            await ctx.Response.WriteAsJsonAsync(new { error = ex.Message });
        }
    }
}

public static class DbErrors
{
    /// <summary>SQL Server 2601 / 2627 = a row broke a unique index (e.g. a parallel duplicate request).</summary>
    public static bool IsUniqueViolation(DbUpdateException ex) =>
        ex.InnerException is SqlException { Number: 2601 or 2627 };
}

public static class ClaimNames
{
    public const string UserId = "uid";
    public const string CompanyId = "cid";
    public const string DriverId = "did";
    public const string WarehouseId = "wid";
}

/// <summary>The logged-in user, read from the JWT.</summary>
public class CurrentUser(IHttpContextAccessor http)
{
    private ClaimsPrincipal User => http.HttpContext?.User ?? new ClaimsPrincipal();

    public int UserId => int.Parse(User.FindFirstValue(ClaimNames.UserId) ?? "0");
    public int CompanyId => int.Parse(User.FindFirstValue(ClaimNames.CompanyId) ?? "0");
    public int? DriverId => int.TryParse(User.FindFirstValue(ClaimNames.DriverId), out var d) ? d : null;
    public int? WarehouseId => int.TryParse(User.FindFirstValue(ClaimNames.WarehouseId), out var w) ? w : null;
    public UserRole Role => Enum.TryParse<UserRole>(User.FindFirstValue(ClaimTypes.Role), out var r) ? r : UserRole.Driver;

    public int RequireDriverId() =>
        DriverId ?? throw new BusinessException("This action is only for drivers.", 403);
}

public static class Roles
{
    public const string Admin = nameof(UserRole.Admin);
    public const string Dispatcher = nameof(UserRole.Dispatcher);
    public const string Warehouse = nameof(UserRole.Warehouse);
    public const string Accountant = nameof(UserRole.Accountant);
    public const string Driver = nameof(UserRole.Driver);
    public const string Manager = nameof(UserRole.Manager);

    public const string Office = $"{Admin},{Dispatcher},{Warehouse},{Accountant},{Manager}";
    public const string Planning = $"{Admin},{Dispatcher}";
}

public static class Geo
{
    /// <summary>Haversine distance in meters.</summary>
    public static double DistanceMeters(double lat1, double lng1, double lat2, double lng2)
    {
        const double R = 6371000;
        double ToRad(double d) => d * Math.PI / 180;
        var dLat = ToRad(lat2 - lat1);
        var dLng = ToRad(lng2 - lng1);
        var a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) +
                Math.Cos(ToRad(lat1)) * Math.Cos(ToRad(lat2)) * Math.Sin(dLng / 2) * Math.Sin(dLng / 2);
        return R * 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
    }
}

public class DeliveryOptions
{
    /// <summary>Allowed distance between the driver and the customer at check-in (section 19).</summary>
    public double AllowedCheckInRadiusMeters { get; set; } = 300;

    /// <summary>
    /// When false, check-in is never refused for distance (GPS is still saved with the distance, if the phone sends it).
    /// Turned off for now in appsettings.json while testing; set to true to enforce the §19 radius rule again.
    /// </summary>
    public bool EnforceCheckInRadius { get; set; } = true;
    public string ProofStoragePath { get; set; } = "Storage/proofs";
    public int ErpSyncIntervalSeconds { get; set; } = 60;
    public int ErpMaxRetries { get; set; } = 5;
}
