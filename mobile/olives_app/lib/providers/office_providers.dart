import 'dart:async';

import 'package:flutter/material.dart';

import '../core/enums.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';
import 'base.dart';

/// Bottom navigation index of the Back Office shell.
class OfficeNavProvider extends ChangeNotifier {
  int index = 0;
  void select(int i) {
    index = i;
    notifyListeners();
  }
}

// ---------------- Dashboard (section 13) ----------------
class DashboardProvider extends ChangeNotifier with AsyncState {
  DashboardProvider(this._repo);
  final DashboardRepository _repo;

  Dashboard? data;

  Future<void> load() => run(() async => data = await _repo.get());
}

// ---------------- Live tracking (latest position of each driver) ----------------
/// Refreshes by itself every 30 seconds while the tab exists.
class LiveProvider extends ChangeNotifier with AsyncState {
  LiveProvider(this._repo) {
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => load());
  }
  final DashboardRepository _repo;
  Timer? _timer;

  List<LivePosition> positions = [];
  DateTime? updatedAt;

  Future<void> load() => run(() async {
        positions = await _repo.live();
        updatedAt = DateTime.now();
      });

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

// ---------------- Invoices (sections 05, 06) ----------------
/// "Send missing items": which returned quantities of a partially delivered invoice go out again
/// (e.g. replacements for damaged or expired goods). Default = everything that came back.
class RedeliveryProvider extends ChangeNotifier with AsyncState {
  RedeliveryProvider(this._repo, this.invoice);
  final InvoiceRepository _repo;
  final InvoiceSummary invoice;

  List<InvoiceLine> lines = []; // only lines with returned goods
  final Map<int, double> qty = {};
  final noteController = TextEditingController();

  Future<void> load() => run(() async {
        lines = (await _repo.lines(invoice.id)).where((l) => l.qtyReturned > 0).toList();
        for (final l in lines) {
          qty[l.id] = l.qtyReturned;
        }
      });

  void change(InvoiceLine l, double by) {
    qty[l.id] = ((qty[l.id] ?? 0) + by).clamp(0, l.qtyReturned).toDouble();
    notifyListeners();
  }

  double get totalQty => qty.values.fold(0, (a, b) => a + b);
  double get value => lines.fold(0, (s, l) => s + l.valueOf(qty[l.id] ?? 0));

  Future<bool> submit() => run(() => _repo.redeliver(
      invoice.id, {for (final e in qty.entries) if (e.value > 0) e.key: e.value}, noteController.text.trim()));

  @override
  void dispose() {
    noteController.dispose();
    super.dispose();
  }
}

class InvoicesProvider extends ChangeNotifier with AsyncState {
  InvoicesProvider(this._repo);
  final InvoiceRepository _repo;

  final searchController = TextEditingController();
  List<InvoiceSummary> invoices = [];
  DeliveryStatus? statusFilter = DeliveryStatus.pending;
  final Set<int> selected = {};
  String? message;

  List<InvoiceSummary> get selectedInvoices => invoices.where((i) => selected.contains(i.id)).toList();
  double get selectedWeight => selectedInvoices.fold(0, (s, i) => s + i.totalWeightKg);
  double get selectedValue => selectedInvoices.fold(0, (s, i) => s + i.totalValue);

  /// Plannable = Pending/Rescheduled AND not still on an active trip (the server would refuse it).
  bool canSelect(InvoiceSummary i) =>
      i.activeTripNo == null &&
      (i.deliveryStatus == DeliveryStatus.pending || i.deliveryStatus == DeliveryStatus.rescheduled);

  Future<void> load() => run(() async {
        invoices = await _repo.list(status: statusFilter, search: searchController.text.trim());
        selected.removeWhere((id) => !invoices.any((i) => i.id == id));
      });

  void setFilter(DeliveryStatus? s) {
    statusFilter = s;
    selected.clear();
    load();
  }

  void toggle(int id) {
    selected.contains(id) ? selected.remove(id) : selected.add(id);
    notifyListeners();
  }

  void clearSelection() {
    selected.clear();
    notifyListeners();
  }

  Future<void> importFromErp() async {
    final ok = await run(() async {
      final r = await _repo.importFromErp();
      message = 'Imported ${r['newInvoices']} new invoice(s) from the ERP.';
    });
    if (ok) await load();
  }

  void clearMessage() {
    message = null;
    notifyListeners();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }
}

// ---------------- Manual assignment: create a trip (section 06, 07) ----------------
class CreateTripProvider extends ChangeNotifier with AsyncState {
  CreateTripProvider(this._master, this._trips, this.invoices);
  final MasterDataRepository _master;
  final TripRepository _trips;
  final List<InvoiceSummary> invoices;

  List<IdName> drivers = [];
  List<Vehicle> vehicles = [];
  List<IdName> warehouses = [];

  int? driverId;
  int? vehicleId;
  int? warehouseId;
  DateTime tripDate = DateTime.now();
  TripDetail? created;

  double get totalWeight => invoices.fold(0, (s, i) => s + i.totalWeightKg);
  double get totalValue => invoices.fold(0, (s, i) => s + i.totalValue);
  int get customerCount => invoices.map((i) => i.customerName).toSet().length;

  Vehicle? get vehicle => vehicles.where((v) => v.id == vehicleId).firstOrNull;
  bool get overCapacity => vehicle != null && totalWeight > vehicle!.maxWeightKg;
  bool get canSubmit => driverId != null && vehicleId != null && warehouseId != null && !busy;

  Future<void> load() => run(() async {
        drivers = await _master.drivers();
        vehicles = await _master.vehicles();
        warehouses = await _master.warehouses();
        // Pre-select the warehouse of the invoices (they must all be from the same one).
        final w = invoices.first.warehouse;
        warehouseId = warehouses.where((x) => x.name == w).firstOrNull?.id;
      });

  void setDriver(int? v) => _set(() => driverId = v);
  void setVehicle(int? v) => _set(() => vehicleId = v);
  void setWarehouse(int? v) => _set(() => warehouseId = v);
  void setDate(DateTime d) => _set(() => tripDate = d);

  void _set(void Function() f) {
    f();
    notifyListeners();
  }

  Future<bool> submit() => run(() async {
        created = await _trips.create(
          date: tripDate,
          driverId: driverId!,
          vehicleId: vehicleId!,
          warehouseId: warehouseId!,
          invoiceIds: invoices.map((i) => i.id).toList(),
        );
      });
}

// ---------------- Trips list ----------------
/// Used by every trips tab. [statuses] turns it into a work queue, e.g. the warehouse's
/// "To load" = {Assigned, Loading}; null = all statuses. [date] null = all dates.
/// With [alertFor], the list also refreshes every 30 s and raises [alert] when a trip joins it
/// (e.g. warehouse: a new trip to load; accountant: a trip ready to settle).
class TripsProvider extends ChangeNotifier with AsyncState, NewItemsWatch {
  TripsProvider(this._repo, {this.statuses, DateTime? date, bool allDates = false, this.alertFor})
      : date = allDates ? null : (date ?? DateTime.now()) {
    if (alertFor != null) watch(_poll);
  }
  final TripRepository _repo;
  final Set<TripStatus>? statuses;
  final String Function(List<TripSummary> fresh)? alertFor;

  List<TripSummary> trips = [];
  DateTime? date;

  Future<void> load() => run(_fetch);

  Future<void> _fetch() async {
    // The API filters by one status; a queue may need several, so filter here.
    final all = await _repo.list(date: date, status: statuses?.length == 1 ? statuses!.first : null);
    trips = statuses == null ? all : all.where((t) => statuses!.contains(t.status)).toList();
    if (alertFor != null) noteIds<TripSummary>(trips, (t) => t.id, alertFor!);
  }

  Future<void> _poll() async {
    if (busy) return;
    try {
      await _fetch();
      safeNotify();
    } catch (_) {}
  }

  @override
  void dispose() {
    stopWatching();
    super.dispose();
  }

  void setDate(DateTime? d) {
    date = d;
    load();
  }
}

// ---------------- Collections (accountant): closed trips + amounts ----------------
class CollectionsProvider extends ChangeNotifier with AsyncState {
  CollectionsProvider(this._trips, this._settlements);
  final TripRepository _trips;
  final SettlementRepository _settlements;

  List<TripCollection> rows = [];
  DateTime? date = DateTime.now();

  double get totalCollected => rows.fold(0, (s, r) => s + r.settlement.collectedAmount);
  double get totalCredit => rows.fold(0, (s, r) => s + r.settlement.creditSales);
  double get totalDelivered => rows.fold(0, (s, r) => s + r.settlement.deliveredValue);

  Future<void> load() => run(() async {
        final closed = await _trips.list(date: date, status: TripStatus.closed);
        // One settlement call per trip — fine for a day's trips; a summary endpoint would be better at scale.
        final settlements = await Future.wait(closed.map((t) => _settlements.get(t.id)));
        rows = [for (var i = 0; i < closed.length; i++) TripCollection(closed[i], settlements[i])];
      });

  void setDate(DateTime? d) {
    date = d;
    load();
  }
}

// ---------------- ERP integration log (admin) ----------------
class ErpLogProvider extends ChangeNotifier with AsyncState {
  ErpLogProvider(this._repo);
  final IntegrationRepository _repo;

  List<IntegrationLogEntry> entries = [];
  bool failedOnly = false;

  Future<void> load() => run(() async => entries = await _repo.log(failedOnly: failedOnly));

  void setFailedOnly(bool v) {
    failedOnly = v;
    load();
  }
}

// ---------------- Trip detail (section 07) ----------------
class TripDetailProvider extends ChangeNotifier with AsyncState {
  TripDetailProvider(this._repo, this.tripId);
  final TripRepository _repo;
  final int tripId;

  TripDetail? detail;

  bool get editable =>
      detail != null && (detail!.trip.status == TripStatus.draft || detail!.trip.status == TripStatus.assigned);

  Future<void> load() => run(() async => detail = await _repo.get(tripId));

  Future<void> removeInvoice(int invoiceId) => run(() async => detail = await _repo.removeInvoice(tripId, invoiceId));

  /// Moves a stop up or down, then saves the new order.
  Future<void> moveStop(int index, int delta) async {
    final stops = List.of(detail!.stops);
    final target = index + delta;
    if (target < 0 || target >= stops.length) return;
    final s = stops.removeAt(index);
    stops.insert(target, s);
    await run(() async => detail = await _repo.reorder(tripId, stops.map((e) => e.id).toList()));
  }

  Future<bool> cancel() => run(() => _repo.cancel(tripId));
}

// ---------------- Loading (section 08) ----------------
class LoadingProvider extends ChangeNotifier with AsyncState {
  LoadingProvider(this._repo, this.tripId, {required this.asDriver, required this.canLoad});
  final LoadingRepository _repo;
  final int tripId;
  final bool asDriver;

  /// Warehouse counts / scans / confirms; the driver scans and confirms.
  /// Dispatcher and admin only watch (the API returns 403 for them) — they may still start preparing.
  final bool canLoad;

  LoadingSheet? sheet;
  bool notStarted = false;
  String? lastScan;

  Future<void> load() async {
    final ok = await run(() async {
      sheet = await _repo.sheet(tripId);
      notStarted = false;
    });
    if (!ok && (error?.contains('not started') ?? false)) {
      notStarted = true;
      clearError();
    }
  }

  Future<void> start() => run(() async {
        sheet = await _repo.start(tripId);
        notStarted = false;
      });

  // ---- Driver's own check of the load (section 08) ----
  // The warehouse's count lives on the server. The driver verifies it item by item, either by
  // scanning the barcode or by counting by hand and tapping the item. These ticks are the driver's
  // own checklist: they never change the warehouse's count, so the two-person check stays intact.
  final Set<int> driverChecked = {};

  bool isChecked(LoadingLine l) => asDriver ? driverChecked.contains(l.itemId) : l.isComplete;
  int get checkedCount => sheet?.lines.where(isChecked).length ?? 0;
  bool get allChecked => sheet != null && sheet!.lines.every(isChecked);

  /// Driver: tap an item after counting it by hand (tap again to undo).
  void toggleCheck(int itemId) {
    if (!driverChecked.remove(itemId)) driverChecked.add(itemId);
    safeNotify();
  }

  /// Confirm is allowed once everything is loaded by the warehouse — and, for the driver,
  /// once he has checked every item himself.
  bool get canConfirm => sheet != null && sheet!.allLoaded && (!asDriver || allChecked);

  /// Driver ticked everything, but the warehouse hasn't finished its count yet.
  bool get waitingForWarehouse => asDriver && allChecked && !(sheet?.allLoaded ?? false);

  Future<void> scan(String barcode) => run(() async {
        if (asDriver) {
          // Driver scan = tick that item on his checklist (doesn't touch the warehouse count).
          final line = sheet?.lines.where((l) => l.barcode == barcode).firstOrNull;
          if (line == null) throw Exception('Barcode $barcode is not on this trip.');
          driverChecked.add(line.itemId);
        } else {
          sheet = await _repo.scan(tripId, barcode);
        }
        lastScan = barcode;
      });

  Future<void> setQty(int itemId, double q) => run(() async => sheet = await _repo.setQty(tripId, itemId, q));

  Future<void> confirm() => run(() async {
        sheet = asDriver ? await _repo.confirmDriver(tripId) : await _repo.confirmWarehouse(tripId);
      });
}

// ---------------- Settlement (section 14) ----------------
class SettlementProvider extends ChangeNotifier with AsyncState {
  SettlementProvider(this._repo, this.tripId);
  final SettlementRepository _repo;
  final int tripId;

  Settlement? data;
  final Map<int, TextEditingController> receivedControllers = {};

  Future<void> load() => run(() async {
        data = await _repo.get(tripId);
        for (final r in data!.returns) {
          receivedControllers.putIfAbsent(
            r.itemId,
            () => TextEditingController(
                text: (r.qtyReceivedBack == 0 ? r.qtyExpectedBack : r.qtyReceivedBack).toString()),
          );
        }
      });

  Future<void> confirmReturns() => run(() async {
        final map = <int, double>{};
        receivedControllers.forEach((id, c) => map[id] = double.tryParse(c.text) ?? 0);
        data = await _repo.confirmReturns(tripId, map);
      });

  Future<void> confirmMoney() => run(() async => data = await _repo.confirmMoney(tripId));
  Future<void> close() => run(() async => data = await _repo.close(tripId));

  @override
  void dispose() {
    for (final c in receivedControllers.values) {
      c.dispose();
    }
    super.dispose();
  }
}
