using Olives.Api.Domain;

namespace Olives.Api.Dtos;

// ---------- Auth ----------
public record LoginRequest(string Username, string Password);
public record LoginResponse(string Token, int UserId, string FullName, string Role, int? DriverId);

// ---------- Master data ----------
public record IdName(int Id, string Name);
public record VehicleDto(int Id, string PlateNo, decimal MaxWeightKg, decimal MaxVolumeM3, bool IsActive);
public record DriverDto(int Id, string FullName, string Phone, bool IsActive);
public record FailureReasonDto(int Id, string Code, string NameAr, string NameEn, FailureReasonType Type);
public record CustomerDto(int Id, string ErpCode, string Name, string Phone, string Address, double? Latitude, double? Longitude, string? Zone);

// ---------- Invoices ----------
public record InvoiceListItem(
    int Id, string ErpInvoiceNo, DateTime InvoiceDate, string CustomerName, string? Zone,
    decimal TotalValue, decimal TotalWeightKg, PaymentMethod PaymentType, int Priority,
    DateTime? RequiredDeliveryDate, string Warehouse,
    DeliveryStatus DeliveryStatus, PaymentStatus PaymentStatus, ErpSyncStatus ErpSyncStatus,
    string? ActiveTripNo = null); // the trip it is on right now (a rescheduled invoice stays on its trip until that trip is closed)

public record InvoiceLineDto(
    int Id, int ItemId, string ItemName, string Unit, decimal QtyOrdered, decimal QtyDelivered,
    decimal QtyReturned, decimal QtyRemaining, decimal UnitPrice, decimal TaxAmount, decimal WeightKg);

public record StatusHistoryDto(DeliveryStatus? From, DeliveryStatus To, DateTime At, string? Note);

/// <summary>Send returned goods of a partially delivered invoice again (e.g. replace damaged items).</summary>
public record RedeliverLine(int InvoiceLineId, decimal Qty);
public record RedeliverRequest(List<RedeliverLine> Lines, string? Note);

public record InvoiceDetail(InvoiceListItem Header, string DeliveryAddress, CustomerDto Customer,
    List<InvoiceLineDto> Lines, List<StatusHistoryDto> History);

public record ImportResult(int NewInvoices, int SkippedExisting, int NewCustomers, int NewItems);

// ---------- Trips ----------
public record CreateTripRequest(DateOnly TripDate, int DriverId, int VehicleId, int WarehouseId, List<int> InvoiceIds);
public record AddInvoicesRequest(List<int> InvoiceIds);
public record ReorderStopsRequest(List<int> StopIdsInOrder);
public record AutoAssignRequest(DateOnly TripDate, int WarehouseId);

public record TripListItem(
    int Id, string TripNo, DateOnly TripDate, string DriverName, string VehiclePlate, string Warehouse,
    int CustomerCount, int InvoiceCount, decimal TotalWeightKg, decimal TotalValue,
    TripStatus Status, DateTime? StartedAt, DateTime? EndedAt);

public record TripInvoiceDto(int InvoiceId, string ErpInvoiceNo, decimal TotalValue, PaymentMethod PaymentType,
    DeliveryStatus DeliveryStatus, PaymentStatus PaymentStatus, List<InvoiceLineDto> Lines);

public record TripStopDto(int Id, int Sequence, CustomerDto Customer, DateTime? CheckInAt, DateTime? CheckOutAt,
    List<TripInvoiceDto> Invoices);

public record TripDetail(TripListItem Trip, List<TripStopDto> Stops, List<string> Warnings);

// ---------- Loading ----------
public record LoadingLineDto(int ItemId, string ItemName, string Unit, string? Barcode, decimal QtyRequired, decimal QtyLoaded);
public record LoadingSheetDto(int TripId, string TripNo,
    List<string> InvoiceNos, List<LoadingLineDto> Lines,
    DateTime? WarehouseConfirmedAt, DateTime? DriverConfirmedAt);
public record ScanRequest(string Barcode, decimal Quantity = 1);
public record SetLoadedQtyRequest(int ItemId, decimal QtyLoaded);

// ---------- Driver / delivery ----------
public record GpsPoint(double Latitude, double Longitude);
/// <summary>Latitude/Longitude are optional: the phone may have no GPS fix (only allowed while the radius check is off).</summary>
public record CheckInRequest(double? Latitude, double? Longitude);

public record DeliveryLineInput(int InvoiceLineId, decimal QtyDelivered, decimal QtyReturned, int? ReturnReasonId);

public record RecordDeliveryRequest(
    Guid ClientRequestId,
    int InvoiceId,
    DeliveryStatus Result,              // Delivered / PartiallyDelivered / FailedDelivery / Rescheduled
    List<DeliveryLineInput> Lines,
    int? FailureReasonId,
    DateTime? RescheduledTo,
    string? Notes,
    DateTime PerformedAt,
    double? Latitude,
    double? Longitude);

public record RecordDeliveryResponse(int TransactionId, int AttemptNo, DeliveryStatus InvoiceStatus);

public record RecordCollectionRequest(
    Guid ClientRequestId, int InvoiceId, PaymentMethod Method, decimal Amount,
    string? ChequeNo, DateOnly? ChequeDueDate, string? TransferRef, DateTime CollectedAt);

public record GpsBatchRequest(List<GpsLogInput> Points);
public record GpsLogInput(double Latitude, double Longitude, double? SpeedKmh, DateTime RecordedAt);

public record ProofDto(int Id, int TransactionId, string ReceiverName, DateTime DeliveredAt,
    double? Latitude, double? Longitude, bool HasSignature, int PhotoCount, bool OtpVerified);

// ---------- Settlement ----------
public record SettlementLineDto(int ItemId, string ItemName, decimal QtyExpectedBack, decimal QtyReceivedBack);
public record SettlementDto(
    int TripId, string TripNo, decimal LoadedValue, decimal DeliveredValue, decimal ReturnedValue,
    decimal CreditSales, decimal RequiredCollection, decimal CollectedAmount, decimal Difference,
    DateTime? WarehouseConfirmedAt, DateTime? AccountantConfirmedAt, List<SettlementLineDto> Returns,
    bool CanClose, List<string> Blockers);
public record ConfirmReturnsRequest(List<ReturnReceived> Items);
public record ReturnReceived(int ItemId, decimal QtyReceivedBack);

// ---------- Dashboard / tracking ----------
public record DashboardDto(
    int TotalInvoices, int Delivered, double DeliveredPercent, int Partial, int Failed, int InDelivery,
    int Pending, decimal CollectedToday, int ActiveVehicles,
    Dictionary<string, int> ByStatus, List<DriverPerformance> Drivers);
public record DriverPerformance(int DriverId, string Name, int Trips, int Delivered, int Failed);
public record LivePosition(int DriverId, string DriverName, int? TripId, string? TripNo,
    double Latitude, double Longitude, DateTime RecordedAt);
