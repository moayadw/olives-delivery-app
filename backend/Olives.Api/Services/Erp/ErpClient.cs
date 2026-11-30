using Olives.Api.Domain;

namespace Olives.Api.Services.Erp;

// Section 17 — ERP integration.
// The real ERP (and how to reach it: REST API, DB views, files…) is not decided yet.
// Everything talks to IErpClient, so swapping MockErpClient for a real one changes one line in Program.cs.

public record ErpCustomer(string Code, string Name, string Phone, string Address, double? Lat, double? Lng, string? Zone);
public record ErpItem(string Code, string Name, string Unit, decimal UnitWeightKg, decimal UnitVolumeM3, string? Barcode);
public record ErpInvoiceLine(string ItemCode, string Unit, decimal Qty, decimal UnitPrice, decimal Tax, string? BatchNo);
public record ErpInvoice(
    string InvoiceNo, DateTime Date, string CustomerCode, string DeliveryAddress, decimal Total,
    PaymentMethod PaymentType, DateTime? RequiredDeliveryDate, string WarehouseCode, int Priority,
    List<ErpInvoiceLine> Lines);

/// <summary>What Olives sends back to the ERP after a trip is settled.</summary>
public record ErpDeliveryResult(
    string InvoiceNo,
    string FinalStatus,
    DateTime DeliveredAt,
    List<ErpDeliveryResultLine> Lines,
    string? FailureReasonCode,
    List<ErpCollection> Collections,
    string? ProofReference);
public record ErpDeliveryResultLine(string ItemCode, decimal QtyDelivered, decimal QtyReturned, string? ReturnReasonCode);
public record ErpCollection(string Method, decimal Amount, string? Reference);

public interface IErpClient
{
    Task<List<ErpCustomer>> GetCustomersAsync(CancellationToken ct = default);
    Task<List<ErpItem>> GetItemsAsync(CancellationToken ct = default);
    Task<List<ErpInvoice>> GetNewInvoicesAsync(DateTime? since, CancellationToken ct = default);

    /// <summary>Must be idempotent on the ERP side: the same key sent twice = one transaction.</summary>
    Task<string> PostDeliveryResultAsync(ErpDeliveryResult result, string idempotencyKey, CancellationToken ct = default);
}

/// <summary>Fake ERP for development. Returns the example data from the analysis document.</summary>
public class MockErpClient : IErpClient
{
    private static readonly HashSet<string> Received = new();

    public Task<List<ErpCustomer>> GetCustomersAsync(CancellationToken ct = default) => Task.FromResult(new List<ErpCustomer>
    {
        new("C-001", "Al-Salam Supermarket", "0790000001", "Irbid, University St.", 32.5357, 35.8551, "Irbid North"),
        new("C-002", "Al-Noor Market",       "0790000002", "Irbid, Al-Hashmi St.",  32.5500, 35.8500, "Irbid North"),
        new("C-003", "Family Mart",          "0790000003", "Ramtha, Main St.",      32.5590, 36.0090, "Ramtha"),
        new("C-004", "Fresh Corner",         "0790000004", "Irbid, Al-Huson",       32.4860, 35.8800, "Irbid South"),
        new("C-005", "Green Valley Store",   "0790000005", "Irbid, Al-Hay Al-Shamali", 32.5650, 35.8600, "Irbid North"),
        new("C-006", "City Grocery",         "0790000006", "Irbid, Al-Sareeh",      32.5050, 35.8950, "Irbid South"),
        new("C-007", "Ramtha Fresh",         "0790000007", "Ramtha, Al-Hashemi St.", 32.5620, 36.0150, "Ramtha"),
    });

    public Task<List<ErpItem>> GetItemsAsync(CancellationToken ct = default) => Task.FromResult(new List<ErpItem>
    {
        new("I-ORANGE", "Orange Juice 1L", "Carton", 6.5m, 0.010m, "6251234000011"),
        new("I-APPLE",  "Apple Juice 1L",  "Carton", 6.5m, 0.010m, "6251234000028"),
        new("I-WATER",  "Mineral Water 1.5L", "Pack", 9.2m, 0.012m, "6251234000035"),
    });

    public Task<List<ErpInvoice>> GetNewInvoicesAsync(DateTime? since, CancellationToken ct = default)
    {
        var today = DateTime.UtcNow.Date;
        // Invoices 101–103 from section 08 of the document
        return Task.FromResult(new List<ErpInvoice>
        {
            new("101", today, "C-001", "Irbid, University St.", 0, PaymentMethod.Cash, today.AddDays(1), "WH-IRB", 1, new()
            {
                new("I-ORANGE", "Carton", 20, 12m, 1.92m, null),
                new("I-APPLE",  "Carton", 10, 12m, 0.96m, null),
                new("I-WATER",  "Pack",   30, 3m,  0.72m, null),
            }),
            new("102", today, "C-002", "Irbid, Al-Hashmi St.", 0, PaymentMethod.Credit, today.AddDays(1), "WH-IRB", 2, new()
            {
                new("I-ORANGE", "Carton", 15, 12m, 1.44m, null),
                new("I-APPLE",  "Carton", 20, 12m, 1.92m, null),
                new("I-WATER",  "Pack",   40, 3m,  0.96m, null),
            }),
            new("103", today, "C-003", "Ramtha, Main St.", 0, PaymentMethod.Cheque, today.AddDays(2), "WH-IRB", 3, new()
            {
                new("I-ORANGE", "Carton", 10, 12m, 0.96m, null),
                new("I-APPLE",  "Carton", 15, 12m, 1.44m, null),
                new("I-WATER",  "Pack",   20, 3m,  0.48m, null),
            }),
            new("104", today, "C-004", "Irbid, Al-Huson", 0, PaymentMethod.Cash, today.AddDays(1), "WH-IRB", 2, new()
            {
                new("I-WATER",  "Pack",   50, 3m,  1.20m, null),
            }),
        }.Concat(NewBatch(today)).ToList());
    }

    private static readonly (string Code, string Address)[] DemoCustomers =
    [
        ("C-001", "Irbid, University St."), ("C-002", "Irbid, Al-Hashmi St."), ("C-003", "Ramtha, Main St."),
        ("C-004", "Irbid, Al-Huson"), ("C-005", "Irbid, Al-Hay Al-Shamali"), ("C-006", "Irbid, Al-Sareeh"),
        ("C-007", "Ramtha, Al-Hashemi St."),
    ];

    private static readonly (string Code, string Unit, decimal Price)[] DemoItems =
        [("I-ORANGE", "Carton", 12m), ("I-APPLE", "Carton", 12m), ("I-WATER", "Pack", 3m)];

    /// <summary>
    /// Test data: every import returns 5 NEW invoices (random customer, items, payment type, priority, due date),
    /// so the full flow can be tested again and again. Numbers come from the clock, so they don't repeat.
    /// </summary>
    private static IEnumerable<ErpInvoice> NewBatch(DateTime today)
    {
        var rnd = new Random();
        var baseNo = DateTime.UtcNow.Ticks / TimeSpan.TicksPerSecond % 100_000 * 10; // 6 digits, new every second
        PaymentMethod[] payments = [PaymentMethod.Cash, PaymentMethod.Cash, PaymentMethod.Credit, PaymentMethod.Cheque, PaymentMethod.Transfer];
        for (var i = 0; i < 5; i++)
        {
            var (customer, address) = DemoCustomers[rnd.Next(DemoCustomers.Length)];
            var lines = DemoItems.OrderBy(_ => rnd.Next()).Take(rnd.Next(1, 4))
                .Select(it =>
                {
                    var qty = rnd.Next(1, 9) * 5; // 5..40
                    return new ErpInvoiceLine(it.Code, it.Unit, qty, it.Price, Math.Round(qty * it.Price * 0.016m, 2), null);
                })
                .ToList();
            yield return new ErpInvoice((baseNo + i).ToString(), today, customer, address, 0,
                payments[rnd.Next(payments.Length)], today.AddDays(rnd.Next(0, 3)), "WH-IRB", rnd.Next(1, 4), lines);
        }
    }

    public Task<string> PostDeliveryResultAsync(ErpDeliveryResult result, string idempotencyKey, CancellationToken ct = default)
    {
        var duplicate = !Received.Add(idempotencyKey);
        return Task.FromResult(duplicate
            ? $"{{\"status\":\"already-received\",\"key\":\"{idempotencyKey}\"}}"
            : $"{{\"status\":\"ok\",\"erpDocNo\":\"DLV-{result.InvoiceNo}\"}}");
    }
}
