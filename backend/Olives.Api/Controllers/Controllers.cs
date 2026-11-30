using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Olives.Api.Common;
using Olives.Api.Data;
using Olives.Api.Domain;
using Olives.Api.Dtos;
using Olives.Api.Services;

namespace Olives.Api.Controllers;

// Controllers are thin: they check the role and call a service. Business rules live in Services/.

[ApiController, Route("api/auth")]
public class AuthController(AuthService auth) : ControllerBase
{
    [HttpPost("login"), AllowAnonymous]
    public Task<LoginResponse> Login(LoginRequest req) => auth.LoginAsync(req);
}

// ---------------- Back Office ----------------

[ApiController, Route("api/invoices"), Authorize(Roles = Roles.Office)]
public class InvoicesController(InvoiceService invoices) : ControllerBase
{
    [HttpGet]
    public Task<List<InvoiceListItem>> List([FromQuery] DeliveryStatus? status, [FromQuery] int? warehouseId, [FromQuery] string? search)
        => invoices.ListAsync(status, warehouseId, search);

    [HttpGet("{id:int}")]
    public Task<InvoiceDetail> Get(int id) => invoices.GetAsync(id);

    /// <summary>Phase 1 — pull new invoices from the ERP.</summary>
    [HttpPost("import"), Authorize(Roles = Roles.Planning)]
    public Task<ImportResult> Import() => invoices.ImportFromErpAsync();

    [HttpPost("{id:int}/cancel"), Authorize(Roles = Roles.Planning)]
    public Task Cancel(int id, [FromQuery] string reason) => invoices.CancelAsync(id, reason);

    /// <summary>Partially delivered → send (some of) the returned goods again on a new trip.</summary>
    [HttpPost("{id:int}/redeliver"), Authorize(Roles = Roles.Planning)]
    public Task Redeliver(int id, RedeliverRequest req) => invoices.RedeliverAsync(id, req);
}

[ApiController, Route("api/trips"), Authorize(Roles = Roles.Office)]
public class TripsController(TripService trips) : ControllerBase
{
    [HttpGet]
    public Task<List<TripListItem>> List([FromQuery] DateOnly? date, [FromQuery] TripStatus? status, [FromQuery] int? driverId)
        => trips.ListAsync(date, status, driverId);

    [HttpGet("{id:int}")]
    public Task<TripDetail> Get(int id) => trips.GetAsync(id);

    /// <summary>Manual assignment: dispatcher picks invoices, driver, vehicle, warehouse.</summary>
    [HttpPost, Authorize(Roles = Roles.Planning)]
    public Task<TripDetail> Create(CreateTripRequest req) => trips.CreateAsync(req);

    [HttpPost("{id:int}/invoices"), Authorize(Roles = Roles.Planning)]
    public Task<TripDetail> AddInvoices(int id, AddInvoicesRequest req) => trips.AddInvoicesAsync(id, req);

    [HttpDelete("{id:int}/invoices/{invoiceId:int}"), Authorize(Roles = Roles.Planning)]
    public Task<TripDetail> RemoveInvoice(int id, int invoiceId) => trips.RemoveInvoiceAsync(id, invoiceId);

    [HttpPut("{id:int}/stops/order"), Authorize(Roles = Roles.Planning)]
    public Task<TripDetail> Reorder(int id, ReorderStopsRequest req) => trips.ReorderStopsAsync(id, req);

    [HttpPost("{id:int}/cancel"), Authorize(Roles = Roles.Planning)]
    public Task Cancel(int id) => trips.CancelAsync(id);

    /// <summary>Automatic assignment by zone.</summary>
    [HttpPost("auto-assign"), Authorize(Roles = Roles.Planning)]
    public Task<List<TripDetail>> AutoAssign(AutoAssignRequest req) => trips.AutoAssignByZoneAsync(req);

    [HttpPost("smart-assign"), Authorize(Roles = Roles.Planning)]
    public IActionResult SmartAssign() => StatusCode(501, new { error = "Smart assignment (VRP) is planned for Phase 5." });
}

[ApiController, Route("api/trips/{tripId:int}/loading")]
public class LoadingController(LoadingService loading) : ControllerBase
{
    [HttpGet, Authorize]
    public Task<LoadingSheetDto> Sheet(int tripId) => loading.GetSheetAsync(tripId);

    [HttpPost("start"), Authorize(Roles = $"{Roles.Warehouse},{Roles.Planning}")]
    public Task<LoadingSheetDto> Start(int tripId) => loading.StartPreparingAsync(tripId);

    /// <summary>Barcode verification — used from the phone camera or a scanner.</summary>
    [HttpPost("scan"), Authorize(Roles = $"{Roles.Warehouse},{Roles.Driver}")]
    public Task<LoadingSheetDto> Scan(int tripId, ScanRequest req) => loading.ScanAsync(tripId, req);

    [HttpPut("qty"), Authorize(Roles = Roles.Warehouse)]
    public Task<LoadingSheetDto> SetQty(int tripId, SetLoadedQtyRequest req) => loading.SetLoadedQtyAsync(tripId, req);

    [HttpPost("confirm/warehouse"), Authorize(Roles = Roles.Warehouse)]
    public Task<LoadingSheetDto> ConfirmWarehouse(int tripId) => loading.ConfirmByWarehouseAsync(tripId);

    [HttpPost("confirm/driver"), Authorize(Roles = Roles.Driver)]
    public Task<LoadingSheetDto> ConfirmDriver(int tripId) => loading.ConfirmByDriverAsync(tripId);
}

[ApiController, Route("api/trips/{tripId:int}/settlement")]
public class SettlementController(SettlementService settlement) : ControllerBase
{
    [HttpGet, Authorize(Roles = Roles.Office)]
    public Task<SettlementDto> Get(int tripId) => settlement.BuildAsync(tripId);

    [HttpPost("returns"), Authorize(Roles = Roles.Warehouse)]
    public Task<SettlementDto> ConfirmReturns(int tripId, ConfirmReturnsRequest req) => settlement.ConfirmReturnsAsync(tripId, req);

    [HttpPost("money"), Authorize(Roles = Roles.Accountant)]
    public Task<SettlementDto> ConfirmMoney(int tripId) => settlement.ConfirmMoneyAsync(tripId);

    [HttpPost("close"), Authorize(Roles = $"{Roles.Accountant},{Roles.Admin}")]
    public Task<SettlementDto> Close(int tripId) => settlement.CloseAsync(tripId);
}

[ApiController, Route("api/dashboard"), Authorize(Roles = Roles.Office)]
public class DashboardController(DashboardService dashboard) : ControllerBase
{
    [HttpGet]
    public Task<DashboardDto> Get([FromQuery] DateOnly? date) => dashboard.GetAsync(date);

    /// <summary>Live tracking — latest position of each driver.</summary>
    [HttpGet("live")]
    public Task<List<LivePosition>> Live() => dashboard.LivePositionsAsync();
}

[ApiController, Route("api/master"), Authorize]
public class MasterDataController(OlivesDbContext db, CurrentUser me) : ControllerBase
{
    [HttpGet("drivers")]
    public Task<List<DriverDto>> Drivers() => db.Drivers.AsNoTracking().Where(d => d.User!.CompanyId == me.CompanyId)
        .Select(d => new DriverDto(d.Id, d.User!.FullName, d.Phone, d.IsActive)).ToListAsync();

    [HttpGet("vehicles")]
    public Task<List<VehicleDto>> Vehicles() => db.Vehicles.AsNoTracking().Where(v => v.CompanyId == me.CompanyId)
        .Select(v => new VehicleDto(v.Id, v.PlateNo, v.MaxWeightKg, v.MaxVolumeM3, v.IsActive)).ToListAsync();

    [HttpGet("warehouses")]
    public Task<List<IdName>> Warehouses() => db.Warehouses.AsNoTracking().Where(w => w.Branch!.CompanyId == me.CompanyId)
        .Select(w => new IdName(w.Id, w.Name)).ToListAsync();

    [HttpGet("failure-reasons")]
    public Task<List<FailureReasonDto>> FailureReasons() => db.FailureReasons.AsNoTracking()
        .Select(r => new FailureReasonDto(r.Id, r.Code, r.NameAr, r.NameEn, r.Type)).ToListAsync();

    [HttpGet("customers")]
    public async Task<List<CustomerDto>> Customers() =>
        (await db.Customers.AsNoTracking().Include(c => c.Zone).Where(c => c.CompanyId == me.CompanyId).ToListAsync())
        .Select(Mapping.ToDto).ToList();
}

[ApiController, Route("api/integration"), Authorize(Roles = $"{Roles.Admin},{Roles.Manager}")]
public class IntegrationController(OlivesDbContext db) : ControllerBase
{
    /// <summary>سجل الربط — latest ERP requests/responses.</summary>
    [HttpGet("log")]
    public async Task<IActionResult> Log([FromQuery] bool failedOnly = false)
    {
        var q = db.IntegrationLogs.AsNoTracking();
        if (failedOnly) q = q.Where(l => !l.Success);
        return Ok(await q.OrderByDescending(l => l.CreatedAt).Take(200).ToListAsync());
    }
}

// ---------------- Driver app ----------------

[ApiController, Route("api/driver"), Authorize(Roles = Roles.Driver)]
public class DriverController(DeliveryService delivery, TripService trips) : ControllerBase
{
    [HttpGet("trips")]
    public Task<List<TripListItem>> MyTrips([FromQuery] DateOnly? date) => delivery.MyTripsAsync(date);

    [HttpGet("trips/{tripId:int}")]
    public async Task<TripDetail> Trip(int tripId)
    {
        var detail = await trips.GetAsync(tripId);
        var mine = await delivery.MyTripsAsync(null);
        if (mine.All(t => t.Id != tripId)) throw new BusinessException("Not your trip.", 403);
        return detail;
    }

    [HttpPost("trips/{tripId:int}/start")]
    public Task Start(int tripId) => delivery.StartTripAsync(tripId);

    [HttpPost("trips/{tripId:int}/end")]
    public Task<SettlementDto> End(int tripId) => delivery.EndTripAsync(tripId);

    [HttpPost("stops/{stopId:int}/check-in")]
    public Task CheckIn(int stopId, CheckInRequest req) => delivery.CheckInAsync(stopId, req);

    [HttpPost("stops/{stopId:int}/check-out")]
    public Task CheckOut(int stopId) => delivery.CheckOutAsync(stopId);

    /// <summary>Full / partial / failed / rescheduled. Idempotent by ClientRequestId.</summary>
    [HttpPost("deliveries")]
    public Task<RecordDeliveryResponse> RecordDelivery(RecordDeliveryRequest req) => delivery.RecordDeliveryAsync(req);

    /// <summary>POD — multipart: signature (file), photos (files), receiverName, deliveredAt, lat, lng, otpVerified.</summary>
    [HttpPost("deliveries/{transactionId:int}/proof"), RequestSizeLimit(30_000_000)]
    public Task<ProofDto> Proof(int transactionId, [FromForm] string receiverName, [FromForm] DateTime deliveredAt,
        [FromForm] double? lat, [FromForm] double? lng, [FromForm] bool otpVerified, IFormFile? signature)
        => delivery.SaveProofAsync(transactionId, receiverName, deliveredAt, lat, lng, otpVerified, signature, Request.Form.Files);

    [HttpPost("collections")]
    public Task Collect(RecordCollectionRequest req) => delivery.RecordCollectionAsync(req);

    [HttpPost("gps")]
    public Task Gps(GpsBatchRequest req) => delivery.LogGpsAsync(req);
}

[ApiController, Route("api/proofs"), Authorize(Roles = Roles.Office)]
public class ProofFilesController(DeliveryService delivery) : ControllerBase
{
    [HttpGet("{proofId:int}/signature")]
    public async Task<IActionResult> Signature(int proofId)
    {
        var (path, type) = await delivery.GetProofFileAsync(proofId, "signature");
        return PhysicalFile(path, type);
    }

    [HttpGet("{proofId:int}/photos/{index:int}")]
    public async Task<IActionResult> Photo(int proofId, int index)
    {
        var (path, type) = await delivery.GetProofFileAsync(proofId, "photo", index);
        return PhysicalFile(path, type);
    }
}
