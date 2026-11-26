using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Olives.Api.Domain;
using Olives.Api.Domain.Entities;

namespace Olives.Api.Data;

/// <summary>Development data. Customers, items and invoices come from POST /api/invoices/import (mock ERP).</summary>
public static class SeedData
{
    public const string DefaultPassword = "Pass@123";

    public static async Task RunAsync(OlivesDbContext db, IPasswordHasher<AppUser> hasher)
    {
        if (await db.Companies.AnyAsync()) return;

        var company = new Company { Name = "Olives Demo Co." };
        db.Companies.Add(company);
        await db.SaveChangesAsync();

        var branch = new Branch { CompanyId = company.Id, Name = "North Branch" };
        db.Branches.Add(branch);
        await db.SaveChangesAsync();

        db.Warehouses.AddRange(
            new Warehouse { BranchId = branch.Id, ErpCode = "WH-IRB", Name = "Irbid Warehouse", Latitude = 32.5400, Longitude = 35.8600 },
            new Warehouse { BranchId = branch.Id, ErpCode = "WH-AMM", Name = "Amman Warehouse", Latitude = 31.9539, Longitude = 35.9106 });

        AppUser User(string username, string name, UserRole role)
        {
            var u = new AppUser { CompanyId = company.Id, Username = username, FullName = name, Role = role };
            u.PasswordHash = hasher.HashPassword(u, DefaultPassword);
            return u;
        }
        var driverUser1 = User("driver1", "Ahmad Driver", UserRole.Driver);
        var driverUser2 = User("driver2", "Omar Driver", UserRole.Driver);
        db.Users.AddRange(
            User("admin", "System Admin", UserRole.Admin),
            User("dispatcher", "Sara Dispatcher", UserRole.Dispatcher),
            User("warehouse", "Khaled Warehouse", UserRole.Warehouse),
            User("accountant", "Lina Accountant", UserRole.Accountant),
            User("manager", "Yousef Manager", UserRole.Manager),
            driverUser1, driverUser2);
        await db.SaveChangesAsync();

        var d1 = new Driver { UserId = driverUser1.Id, Phone = "0791111111", NationalIdRef = "D-001" };
        var d2 = new Driver { UserId = driverUser2.Id, Phone = "0792222222", NationalIdRef = "D-002" };
        db.Drivers.AddRange(d1, d2);
        await db.SaveChangesAsync();

        db.Zones.AddRange(
            new Zone { CompanyId = company.Id, Name = "Irbid North", DefaultDriverId = d1.Id },
            new Zone { CompanyId = company.Id, Name = "Irbid South", DefaultDriverId = d1.Id },
            new Zone { CompanyId = company.Id, Name = "Ramtha", DefaultDriverId = d2.Id });

        db.Vehicles.AddRange(
            new Vehicle { CompanyId = company.Id, PlateNo = "10-12345", MaxWeightKg = 2500, MaxVolumeM3 = 12 },
            new Vehicle { CompanyId = company.Id, PlateNo = "10-67890", MaxWeightKg = 1500, MaxVolumeM3 = 8 });

        db.FailureReasons.AddRange(
            new FailureReason { Code = "CLOSED",   NameAr = "المحل مغلق",        NameEn = "Customer closed",     Type = FailureReasonType.Rejection },
            new FailureReason { Code = "REFUSED",  NameAr = "رفض الاستلام",      NameEn = "Customer refused",    Type = FailureReasonType.Rejection },
            new FailureReason { Code = "ADDRESS",  NameAr = "عنوان خاطئ",        NameEn = "Wrong address",       Type = FailureReasonType.Rejection },
            new FailureReason { Code = "POSTPONE", NameAr = "طلب التأجيل",       NameEn = "Customer postponed",  Type = FailureReasonType.Postponement },
            new FailureReason { Code = "DAMAGED",  NameAr = "بضاعة تالفة",       NameEn = "Damaged goods",       Type = FailureReasonType.Return },
            new FailureReason { Code = "EXPIRED",  NameAr = "منتهية الصلاحية",   NameEn = "Expired goods",       Type = FailureReasonType.Return },
            new FailureReason { Code = "EXCESS",   NameAr = "كمية زائدة",        NameEn = "Excess quantity",     Type = FailureReasonType.Return });

        await db.SaveChangesAsync();
    }
}
