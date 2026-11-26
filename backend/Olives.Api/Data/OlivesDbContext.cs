using Microsoft.EntityFrameworkCore;
using Olives.Api.Domain.Entities;

namespace Olives.Api.Data;

public class OlivesDbContext(DbContextOptions<OlivesDbContext> options) : DbContext(options)
{
    // Master data
    public DbSet<Company> Companies => Set<Company>();
    public DbSet<Branch> Branches => Set<Branch>();
    public DbSet<Warehouse> Warehouses => Set<Warehouse>();
    public DbSet<Zone> Zones => Set<Zone>();
    public DbSet<Customer> Customers => Set<Customer>();
    public DbSet<CustomerDeliveryWindow> CustomerDeliveryWindows => Set<CustomerDeliveryWindow>();
    public DbSet<Item> Items => Set<Item>();
    public DbSet<Vehicle> Vehicles => Set<Vehicle>();
    public DbSet<Driver> Drivers => Set<Driver>();
    public DbSet<FailureReason> FailureReasons => Set<FailureReason>();
    public DbSet<AppUser> Users => Set<AppUser>();

    // Invoices
    public DbSet<InvoiceHeader> Invoices => Set<InvoiceHeader>();
    public DbSet<InvoiceLine> InvoiceLines => Set<InvoiceLine>();
    public DbSet<StatusHistory> StatusHistory => Set<StatusHistory>();

    // Trips & loading
    public DbSet<TripHeader> Trips => Set<TripHeader>();
    public DbSet<TripInvoice> TripInvoices => Set<TripInvoice>();
    public DbSet<TripStop> TripStops => Set<TripStop>();
    public DbSet<LoadingHeader> Loadings => Set<LoadingHeader>();
    public DbSet<LoadingLine> LoadingLines => Set<LoadingLine>();

    // Delivery, proof, money
    public DbSet<DeliveryTransaction> Transactions => Set<DeliveryTransaction>();
    public DbSet<DeliveryTransactionLine> TransactionLines => Set<DeliveryTransactionLine>();
    public DbSet<DeliveryProof> Proofs => Set<DeliveryProof>();
    public DbSet<Collection> Collections => Set<Collection>();
    public DbSet<SettlementHeader> Settlements => Set<SettlementHeader>();
    public DbSet<SettlementLine> SettlementLines => Set<SettlementLine>();

    // Tracking & logs
    public DbSet<GpsLog> GpsLogs => Set<GpsLog>();
    public DbSet<IntegrationLog> IntegrationLogs => Set<IntegrationLog>();
    public DbSet<AuditLog> AuditLogs => Set<AuditLog>();

    /// <summary>
    /// Runs a multi-step operation in one database transaction, so nothing is left half-saved.
    /// If a transaction is already open (a nested call), the work simply joins it.
    /// </summary>
    public async Task<T> InTransactionAsync<T>(Func<Task<T>> work)
    {
        if (Database.CurrentTransaction is not null) return await work();
        await using var tx = await Database.BeginTransactionAsync();
        var result = await work();
        await tx.CommitAsync();
        return result;          // leaving without Commit (exception) rolls everything back
    }

    public Task InTransactionAsync(Func<Task> work) => InTransactionAsync(async () => { await work(); return true; });

    protected override void ConfigureConventions(ModelConfigurationBuilder b)
    {
        b.Properties<decimal>().HavePrecision(18, 3);
    }

    protected override void OnModelCreating(ModelBuilder m)
    {
        // Table names from section 16 of the analysis document
        m.Entity<InvoiceHeader>().ToTable("DeliveryInvoiceHF");
        m.Entity<InvoiceLine>().ToTable("DeliveryInvoiceDF");
        m.Entity<TripHeader>().ToTable("DeliveryTripsHF");
        m.Entity<TripInvoice>().ToTable("DeliveryTripsDF");
        m.Entity<TripStop>().ToTable("DeliveryTripStops");
        m.Entity<LoadingHeader>().ToTable("DeliveryLoadingHF");
        m.Entity<LoadingLine>().ToTable("DeliveryLoadingDF");
        m.Entity<DeliveryTransaction>().ToTable("DeliveryTransactionsHF");
        m.Entity<DeliveryTransactionLine>().ToTable("DeliveryTransactionsDF");
        m.Entity<DeliveryProof>().ToTable("DeliveryProof");
        m.Entity<StatusHistory>().ToTable("DeliveryStatusHistory");
        m.Entity<FailureReason>().ToTable("DeliveryFailureReasons");
        m.Entity<Collection>().ToTable("DeliveryCollections");
        m.Entity<SettlementHeader>().ToTable("DeliverySettlementHF");
        m.Entity<SettlementLine>().ToTable("DeliverySettlementDF");
        m.Entity<Vehicle>().ToTable("DeliveryVehicles");
        m.Entity<GpsLog>().ToTable("DeliveryGPSLog");
        m.Entity<IntegrationLog>().ToTable("DeliveryIntegrationLog");

        // Relationships
        m.Entity<TripHeader>().HasMany(t => t.Stops).WithOne().HasForeignKey(s => s.TripId);
        m.Entity<TripHeader>().HasMany(t => t.Invoices).WithOne(i => i.Trip!).HasForeignKey(i => i.TripId);
        m.Entity<LoadingHeader>().HasMany(l => l.Lines).WithOne().HasForeignKey(l => l.LoadingId);
        m.Entity<DeliveryTransaction>().HasMany(t => t.Lines).WithOne().HasForeignKey(l => l.TransactionId);
        m.Entity<DeliveryTransaction>().HasOne(t => t.Proof).WithOne().HasForeignKey<DeliveryProof>(p => p.TransactionId);
        m.Entity<SettlementHeader>().HasMany(s => s.Lines).WithOne().HasForeignKey(l => l.SettlementId);
        m.Entity<Customer>().HasMany(c => c.DeliveryWindows).WithOne().HasForeignKey(w => w.CustomerId);

        // Business-rule indexes (section 19)
        // An invoice can be active on only ONE trip at a time.
        m.Entity<TripInvoice>().HasIndex(x => x.InvoiceId).IsUnique().HasFilter("[IsActive] = 1");
        // The same offline record can't be saved twice.
        m.Entity<DeliveryTransaction>().HasIndex(x => x.ClientRequestId).IsUnique();
        // No double confirmation: one result per invoice per trip, even for parallel requests.
        m.Entity<DeliveryTransaction>().HasIndex(x => new { x.InvoiceId, x.TripId }).IsUnique();
        m.Entity<Collection>().HasIndex(x => x.ClientRequestId).IsUnique();
        m.Entity<IntegrationLog>().HasIndex(x => x.IdempotencyKey);

        m.Entity<InvoiceHeader>().HasIndex(x => new { x.CompanyId, x.ErpInvoiceNo }).IsUnique();
        m.Entity<InvoiceHeader>().HasIndex(x => x.DeliveryStatus);
        m.Entity<TripHeader>().HasIndex(x => x.TripNo).IsUnique();
        m.Entity<AppUser>().HasIndex(x => x.Username).IsUnique();
        m.Entity<Customer>().HasIndex(x => new { x.CompanyId, x.ErpCode }).IsUnique();
        m.Entity<Item>().HasIndex(x => x.ErpCode).IsUnique();
        m.Entity<GpsLog>().HasIndex(x => new { x.DriverId, x.RecordedAt });

        // Never cascade-delete delivery history.
        foreach (var fk in m.Model.GetEntityTypes().SelectMany(e => e.GetForeignKeys()))
            fk.DeleteBehavior = DeleteBehavior.Restrict;
    }
}
