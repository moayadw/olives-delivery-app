import '../core/enums.dart';
import '../core/formatters.dart';

// Models mirror the backend DTOs in backend/Olives.Api/Dtos/Dtos.cs.

class AppUser {
  AppUser({required this.token, required this.userId, required this.fullName, required this.role, this.driverId});

  final String token;
  final int userId;
  final String fullName;
  final UserRole role;
  final int? driverId;

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        token: j['token'],
        userId: j['userId'],
        fullName: j['fullName'],
        role: UserRole.from(j['role']),
        driverId: j['driverId'],
      );

  Map<String, dynamic> toJson() =>
      {'token': token, 'userId': userId, 'fullName': fullName, 'role': role.api, 'driverId': driverId};
}

class IdName {
  IdName(this.id, this.name);
  final int id;
  final String name;
  factory IdName.fromJson(Map<String, dynamic> j) => IdName(j['id'], j['name']);
}

class Vehicle {
  Vehicle(this.id, this.plateNo, this.maxWeightKg);
  final int id;
  final String plateNo;
  final double maxWeightKg;
  factory Vehicle.fromJson(Map<String, dynamic> j) => Vehicle(j['id'], j['plateNo'], toDouble(j['maxWeightKg']));
}

class FailureReason {
  FailureReason(this.id, this.code, this.nameAr, this.nameEn, this.type);
  final int id;
  final String code;
  final String nameAr;
  final String nameEn;
  final String type; // Rejection / Postponement / Return
  factory FailureReason.fromJson(Map<String, dynamic> j) =>
      FailureReason(j['id'], j['code'], j['nameAr'], j['nameEn'], j['type']);
}

class Customer {
  Customer(
      {required this.id,
      required this.name,
      required this.phone,
      required this.address,
      this.lat,
      this.lng,
      this.zone});
  final int id;
  final String name;
  final String phone;
  final String address;
  final double? lat;
  final double? lng;
  final String? zone;

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        id: j['id'],
        name: j['name'],
        phone: j['phone'] ?? '',
        address: j['address'] ?? '',
        lat: (j['latitude'] as num?)?.toDouble(),
        lng: (j['longitude'] as num?)?.toDouble(),
        zone: j['zone'],
      );
}

class InvoiceSummary {
  InvoiceSummary({
    required this.id,
    required this.erpInvoiceNo,
    required this.customerName,
    required this.zone,
    required this.totalValue,
    required this.totalWeightKg,
    required this.paymentType,
    required this.priority,
    required this.requiredDeliveryDate,
    required this.warehouse,
    required this.deliveryStatus,
    required this.paymentStatus,
    this.activeTripNo,
  });

  final int id;
  final String erpInvoiceNo;
  final String customerName;
  final String? zone;
  final double totalValue;
  final double totalWeightKg;
  final PaymentMethod paymentType;
  final int priority;
  final DateTime? requiredDeliveryDate;
  final String warehouse;
  final DeliveryStatus deliveryStatus;
  final PaymentStatus paymentStatus;

  /// Trip the invoice is on right now (null = free to plan). A rescheduled invoice stays on its trip until it closes.
  final String? activeTripNo;

  factory InvoiceSummary.fromJson(Map<String, dynamic> j) => InvoiceSummary(
        id: j['id'],
        erpInvoiceNo: j['erpInvoiceNo'],
        customerName: j['customerName'],
        zone: j['zone'],
        totalValue: toDouble(j['totalValue']),
        totalWeightKg: toDouble(j['totalWeightKg']),
        paymentType: PaymentMethod.from(j['paymentType']),
        priority: j['priority'],
        requiredDeliveryDate: toDate(j['requiredDeliveryDate']),
        warehouse: j['warehouse'],
        deliveryStatus: DeliveryStatus.from(j['deliveryStatus']),
        paymentStatus: PaymentStatus.from(j['paymentStatus']),
        activeTripNo: j['activeTripNo'],
      );
}

class InvoiceLine {
  InvoiceLine({
    required this.id,
    required this.itemName,
    required this.unit,
    required this.qtyOrdered,
    required this.qtyDelivered,
    required this.qtyReturned,
    required this.qtyRemaining,
    required this.unitPrice,
    required this.taxAmount,
  });

  final int id;
  final String itemName;
  final String unit;
  final double qtyOrdered;
  final double qtyDelivered;
  final double qtyReturned;
  final double qtyRemaining;
  final double unitPrice;
  final double taxAmount;

  /// Value of [q] pieces of this line, including its share of tax (same formula as the backend).
  double valueOf(double q) => qtyOrdered == 0 ? 0 : q * unitPrice + taxAmount * (q / qtyOrdered);

  factory InvoiceLine.fromJson(Map<String, dynamic> j) => InvoiceLine(
        id: j['id'],
        itemName: j['itemName'],
        unit: j['unit'],
        qtyOrdered: toDouble(j['qtyOrdered']),
        qtyDelivered: toDouble(j['qtyDelivered']),
        qtyReturned: toDouble(j['qtyReturned']),
        qtyRemaining: toDouble(j['qtyRemaining']),
        unitPrice: toDouble(j['unitPrice']),
        taxAmount: toDouble(j['taxAmount']),
      );
}

class TripSummary {
  TripSummary({
    required this.id,
    required this.tripNo,
    required this.tripDate,
    required this.driverName,
    required this.vehiclePlate,
    required this.warehouse,
    required this.customerCount,
    required this.invoiceCount,
    required this.totalWeightKg,
    required this.totalValue,
    required this.status,
    this.startedAt,
    this.endedAt,
  });

  final int id;
  final String tripNo;
  final DateTime tripDate;
  final String driverName;
  final String vehiclePlate;
  final String warehouse;
  final int customerCount;
  final int invoiceCount;
  final double totalWeightKg;
  final double totalValue;
  final TripStatus status;
  final DateTime? startedAt;
  final DateTime? endedAt;

  factory TripSummary.fromJson(Map<String, dynamic> j) => TripSummary(
        id: j['id'],
        tripNo: j['tripNo'],
        tripDate: DateTime.parse(j['tripDate']),
        driverName: j['driverName'],
        vehiclePlate: j['vehiclePlate'],
        warehouse: j['warehouse'],
        customerCount: j['customerCount'],
        invoiceCount: j['invoiceCount'],
        totalWeightKg: toDouble(j['totalWeightKg']),
        totalValue: toDouble(j['totalValue']),
        status: TripStatus.from(j['status']),
        startedAt: toDate(j['startedAt']),
        endedAt: toDate(j['endedAt']),
      );
}

class TripInvoice {
  TripInvoice({
    required this.invoiceId,
    required this.erpInvoiceNo,
    required this.totalValue,
    required this.paymentType,
    required this.deliveryStatus,
    required this.paymentStatus,
    required this.lines,
  });

  final int invoiceId;
  final String erpInvoiceNo;
  final double totalValue;
  final PaymentMethod paymentType;
  final DeliveryStatus deliveryStatus;
  final PaymentStatus paymentStatus;
  final List<InvoiceLine> lines;

  /// Value still to deliver: the full total, or only the resent items of a redelivered invoice.
  double get valueToDeliver => lines.every((l) => l.qtyRemaining == l.qtyOrdered)
      ? totalValue
      : lines.fold(0, (s, l) => s + l.valueOf(l.qtyRemaining));

  /// True once the driver recorded any result for this invoice on this trip.
  bool get isDone => const [
        DeliveryStatus.delivered,
        DeliveryStatus.partiallyDelivered,
        DeliveryStatus.failedDelivery,
        DeliveryStatus.rescheduled,
        DeliveryStatus.returned,
      ].contains(deliveryStatus);

  factory TripInvoice.fromJson(Map<String, dynamic> j) => TripInvoice(
        invoiceId: j['invoiceId'],
        erpInvoiceNo: j['erpInvoiceNo'],
        totalValue: toDouble(j['totalValue']),
        paymentType: PaymentMethod.from(j['paymentType']),
        deliveryStatus: DeliveryStatus.from(j['deliveryStatus']),
        paymentStatus: PaymentStatus.from(j['paymentStatus']),
        lines: (j['lines'] as List).map((e) => InvoiceLine.fromJson(e)).toList(),
      );
}

class TripStop {
  TripStop(
      {required this.id,
      required this.sequence,
      required this.customer,
      this.checkInAt,
      this.checkOutAt,
      required this.invoices});

  final int id;
  final int sequence;
  final Customer customer;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final List<TripInvoice> invoices;

  bool get isDone => checkOutAt != null;

  factory TripStop.fromJson(Map<String, dynamic> j) => TripStop(
        id: j['id'],
        sequence: j['sequence'],
        customer: Customer.fromJson(j['customer']),
        checkInAt: toDate(j['checkInAt']),
        checkOutAt: toDate(j['checkOutAt']),
        invoices: (j['invoices'] as List).map((e) => TripInvoice.fromJson(e)).toList(),
      );
}

class TripDetail {
  TripDetail({required this.trip, required this.stops, required this.warnings});
  final TripSummary trip;
  final List<TripStop> stops;
  final List<String> warnings;

  factory TripDetail.fromJson(Map<String, dynamic> j) => TripDetail(
        trip: TripSummary.fromJson(j['trip']),
        stops: (j['stops'] as List).map((e) => TripStop.fromJson(e)).toList(),
        warnings: (j['warnings'] as List).cast<String>(),
      );
}

class LoadingLine {
  LoadingLine(this.itemId, this.itemName, this.unit, this.barcode, this.qtyRequired, this.qtyLoaded);
  final int itemId;
  final String itemName;
  final String unit;
  final String? barcode;
  final double qtyRequired;
  final double qtyLoaded;
  bool get isComplete => qtyLoaded == qtyRequired;

  factory LoadingLine.fromJson(Map<String, dynamic> j) => LoadingLine(
      j['itemId'], j['itemName'], j['unit'], j['barcode'], toDouble(j['qtyRequired']), toDouble(j['qtyLoaded']));
}

class LoadingSheet {
  LoadingSheet({
    required this.tripId,
    required this.tripNo,
    required this.invoiceNos,
    required this.lines,
    this.warehouseConfirmedAt,
    this.driverConfirmedAt,
  });

  final int tripId;
  final String tripNo;
  final List<String> invoiceNos;
  final List<LoadingLine> lines;
  final DateTime? warehouseConfirmedAt;
  final DateTime? driverConfirmedAt;

  bool get allLoaded => lines.every((l) => l.isComplete);
  double get totalRequired => lines.fold(0, (s, l) => s + l.qtyRequired);
  double get totalLoaded => lines.fold(0, (s, l) => s + l.qtyLoaded);

  factory LoadingSheet.fromJson(Map<String, dynamic> j) => LoadingSheet(
        tripId: j['tripId'],
        tripNo: j['tripNo'],
        invoiceNos: (j['invoiceNos'] as List).cast<String>(),
        lines: (j['lines'] as List).map((e) => LoadingLine.fromJson(e)).toList(),
        warehouseConfirmedAt: toDate(j['warehouseConfirmedAt']),
        driverConfirmedAt: toDate(j['driverConfirmedAt']),
      );
}

class SettlementReturn {
  SettlementReturn(this.itemId, this.itemName, this.qtyExpectedBack, this.qtyReceivedBack);
  final int itemId;
  final String itemName;
  final double qtyExpectedBack;
  final double qtyReceivedBack;
  factory SettlementReturn.fromJson(Map<String, dynamic> j) =>
      SettlementReturn(j['itemId'], j['itemName'], toDouble(j['qtyExpectedBack']), toDouble(j['qtyReceivedBack']));
}

class Settlement {
  Settlement({
    required this.tripId,
    required this.tripNo,
    required this.loadedValue,
    required this.deliveredValue,
    required this.returnedValue,
    required this.creditSales,
    required this.requiredCollection,
    required this.collectedAmount,
    required this.difference,
    this.warehouseConfirmedAt,
    this.accountantConfirmedAt,
    required this.returns,
    required this.canClose,
    required this.blockers,
  });

  final int tripId;
  final String tripNo;
  final double loadedValue;
  final double deliveredValue;
  final double returnedValue;
  final double creditSales;
  final double requiredCollection;
  final double collectedAmount;
  final double difference;
  final DateTime? warehouseConfirmedAt;
  final DateTime? accountantConfirmedAt;
  final List<SettlementReturn> returns;
  final bool canClose;
  final List<String> blockers;

  factory Settlement.fromJson(Map<String, dynamic> j) => Settlement(
        tripId: j['tripId'],
        tripNo: j['tripNo'],
        loadedValue: toDouble(j['loadedValue']),
        deliveredValue: toDouble(j['deliveredValue']),
        returnedValue: toDouble(j['returnedValue']),
        creditSales: toDouble(j['creditSales']),
        requiredCollection: toDouble(j['requiredCollection']),
        collectedAmount: toDouble(j['collectedAmount']),
        difference: toDouble(j['difference']),
        warehouseConfirmedAt: toDate(j['warehouseConfirmedAt']),
        accountantConfirmedAt: toDate(j['accountantConfirmedAt']),
        returns: (j['returns'] as List).map((e) => SettlementReturn.fromJson(e)).toList(),
        canClose: j['canClose'],
        blockers: (j['blockers'] as List).cast<String>(),
      );
}

class DriverPerformance {
  DriverPerformance(this.name, this.trips, this.delivered, this.failed);
  final String name;
  final int trips;
  final int delivered;
  final int failed;
  factory DriverPerformance.fromJson(Map<String, dynamic> j) =>
      DriverPerformance(j['name'], j['trips'], j['delivered'], j['failed']);
}

class Dashboard {
  Dashboard({
    required this.totalInvoices,
    required this.delivered,
    required this.deliveredPercent,
    required this.partial,
    required this.failed,
    required this.inDelivery,
    required this.pending,
    required this.collectedToday,
    required this.activeVehicles,
    required this.drivers,
  });

  final int totalInvoices;
  final int delivered;
  final double deliveredPercent;
  final int partial;
  final int failed;
  final int inDelivery;
  final int pending;
  final double collectedToday;
  final int activeVehicles;
  final List<DriverPerformance> drivers;

  factory Dashboard.fromJson(Map<String, dynamic> j) => Dashboard(
        totalInvoices: j['totalInvoices'],
        delivered: j['delivered'],
        deliveredPercent: toDouble(j['deliveredPercent']),
        partial: j['partial'],
        failed: j['failed'],
        inDelivery: j['inDelivery'],
        pending: j['pending'],
        collectedToday: toDouble(j['collectedToday']),
        activeVehicles: j['activeVehicles'],
        drivers: (j['drivers'] as List).map((e) => DriverPerformance.fromJson(e)).toList(),
      );
}

class LivePosition {
  LivePosition(this.driverName, this.tripNo, this.lat, this.lng, this.recordedAt);
  final String driverName;
  final String? tripNo;
  final double lat;
  final double lng;
  final DateTime recordedAt;
  factory LivePosition.fromJson(Map<String, dynamic> j) => LivePosition(
      j['driverName'], j['tripNo'], toDouble(j['latitude']), toDouble(j['longitude']), DateTime.parse(j['recordedAt']));
}

/// One row of DeliveryIntegrationLog (GET /api/integration/log) — a request to / from the ERP.
class IntegrationLogEntry {
  IntegrationLogEntry({
    required this.id,
    required this.createdAt,
    required this.direction,
    required this.operation,
    this.entityRef,
    required this.idempotencyKey,
    this.requestBody,
    this.responseBody,
    required this.success,
    required this.attemptNo,
    this.error,
  });

  final int id;
  final DateTime createdAt;
  final String direction; // "ERP→Olives" or "Olives→ERP"
  final String operation;
  final String? entityRef;
  final String idempotencyKey;
  final String? requestBody;
  final String? responseBody;
  final bool success;
  final int attemptNo;
  final String? error;

  factory IntegrationLogEntry.fromJson(Map<String, dynamic> j) => IntegrationLogEntry(
        id: j['id'],
        createdAt: DateTime.parse(j['createdAt']),
        direction: j['direction'] ?? '',
        operation: j['operation'] ?? '',
        entityRef: j['entityRef'],
        idempotencyKey: j['idempotencyKey'] ?? '',
        requestBody: j['requestBody'],
        responseBody: j['responseBody'],
        success: j['success'] == true,
        attemptNo: j['attemptNo'] ?? 1,
        error: j['error'],
      );
}

/// A closed trip with its settlement amounts — one row of the accountant's Collections tab.
class TripCollection {
  TripCollection(this.trip, this.settlement);
  final TripSummary trip;
  final Settlement settlement;
}
