using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;
using Olives.Api.Dtos;

namespace Olives.Api.Services;

public class AuthService(OlivesDbContext db, IConfiguration config, IPasswordHasher<AppUser> hasher)
{
    public async Task<LoginResponse> LoginAsync(LoginRequest req)
    {
        var user = await db.Users.FirstOrDefaultAsync(u => u.Username == req.Username && u.IsActive);
        if (user is null || hasher.VerifyHashedPassword(user, user.PasswordHash, req.Password) == PasswordVerificationResult.Failed)
            throw new BusinessException("Wrong username or password.", 401);

        var driverId = user.Role == UserRole.Driver
            ? await db.Drivers.Where(d => d.UserId == user.Id).Select(d => (int?)d.Id).FirstOrDefaultAsync()
            : null;

        var claims = new List<Claim>
        {
            new(ClaimNames.UserId, user.Id.ToString()),
            new(ClaimNames.CompanyId, user.CompanyId.ToString()),
            new(ClaimTypes.Name, user.Username),
            new(ClaimTypes.Role, user.Role.ToString()),
        };
        if (driverId is not null) claims.Add(new(ClaimNames.DriverId, driverId.Value.ToString()));
        if (user.WarehouseId is not null) claims.Add(new(ClaimNames.WarehouseId, user.WarehouseId.Value.ToString()));

        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(config["Jwt:Key"]!));
        var token = new JwtSecurityToken(
            issuer: config["Jwt:Issuer"],
            audience: config["Jwt:Audience"],
            claims: claims,
            expires: DateTime.UtcNow.AddHours(12),
            signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256));

        return new LoginResponse(new JwtSecurityTokenHandler().WriteToken(token), user.Id, user.FullName, user.Role.ToString(), driverId);
    }
}

/// <summary>Section 13 — dashboard, plus live positions for tracking.</summary>
public class DashboardService(OlivesDbContext db, CurrentUser me)
{
    public async Task<DashboardDto> GetAsync(DateOnly? date)
    {
        var day = date ?? DateOnly.FromDateTime(DateTime.UtcNow);
        var invoices = db.Invoices.AsNoTracking().Where(i => i.CompanyId == me.CompanyId);

        var byStatus = await invoices.GroupBy(i => i.DeliveryStatus)
            .Select(g => new { g.Key, Count = g.Count() }).ToListAsync();
        int Count(DeliveryStatus s) => byStatus.FirstOrDefault(x => x.Key == s)?.Count ?? 0;

        var total = byStatus.Where(x => x.Key != DeliveryStatus.Cancelled).Sum(x => x.Count);
        var delivered = Count(DeliveryStatus.Delivered);
        var inDelivery = Count(DeliveryStatus.OutForDelivery);
        var pending = Count(DeliveryStatus.Pending) + Count(DeliveryStatus.Assigned) +
                      Count(DeliveryStatus.Preparing) + Count(DeliveryStatus.Loaded) + Count(DeliveryStatus.Rescheduled);

        var dayStart = day.ToDateTime(TimeOnly.MinValue);
        var collectedToday = await db.Collections.Where(c => c.CollectedAt >= dayStart && c.CollectedAt < dayStart.AddDays(1))
            .SumAsync(c => (decimal?)c.Amount) ?? 0;
        var activeVehicles = await db.Trips.Where(t => t.CompanyId == me.CompanyId && t.Status == TripStatus.InProgress)
            .Select(t => t.VehicleId).Distinct().CountAsync();

        var drivers = await db.Drivers.AsNoTracking().Select(d => new DriverPerformance(
            d.Id, d.User!.FullName,
            db.Trips.Count(t => t.DriverId == d.Id && t.TripDate == day),
            db.Transactions.Count(t => t.DriverId == d.Id && t.Result == DeliveryStatus.Delivered && t.PerformedAt >= dayStart),
            db.Transactions.Count(t => t.DriverId == d.Id && t.Result == DeliveryStatus.FailedDelivery && t.PerformedAt >= dayStart)))
            .ToListAsync();

        return new DashboardDto(total, delivered, total == 0 ? 0 : Math.Round(delivered * 100.0 / total, 1),
            Count(DeliveryStatus.PartiallyDelivered), Count(DeliveryStatus.FailedDelivery) + Count(DeliveryStatus.Returned),
            inDelivery, pending, collectedToday, activeVehicles,
            byStatus.ToDictionary(x => x.Key.ToString(), x => x.Count), drivers);
    }

    /// <summary>Latest point per driver in the last 2 hours.</summary>
    public async Task<List<LivePosition>> LivePositionsAsync()
    {
        var since = DateTime.UtcNow.AddHours(-2);
        var latest = await db.GpsLogs.AsNoTracking().Where(g => g.RecordedAt >= since)
            .GroupBy(g => g.DriverId)
            .Select(g => g.OrderByDescending(x => x.RecordedAt).First())
            .ToListAsync();

        var driverNames = await db.Drivers.Select(d => new { d.Id, d.User!.FullName }).ToDictionaryAsync(d => d.Id, d => d.FullName);
        var tripNos = await db.Trips.Where(t => t.Status == TripStatus.InProgress).ToDictionaryAsync(t => t.Id, t => t.TripNo);

        return latest.Select(g => new LivePosition(g.DriverId, driverNames.GetValueOrDefault(g.DriverId, "?"), g.TripId,
            g.TripId is int t ? tripNos.GetValueOrDefault(t) : null, g.Latitude, g.Longitude, g.RecordedAt)).ToList();
    }
}
