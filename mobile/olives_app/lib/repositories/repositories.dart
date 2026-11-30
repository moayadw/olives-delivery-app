import '../core/api_client.dart';
import '../core/enums.dart';
import '../core/formatters.dart';
import '../models/models.dart';

// Repositories talk to the API and return models. Providers never call http directly.

class AuthRepository {
  AuthRepository(this.api);
  final ApiClient api;

  Future<AppUser> login(String username, String password) async {
    final j = await api.post('/api/auth/login', {'username': username, 'password': password});
    return AppUser.fromJson(j);
  }
}

class MasterDataRepository {
  MasterDataRepository(this.api);
  final ApiClient api;

  Future<List<IdName>> drivers() async =>
      (await api.get('/api/master/drivers') as List).map((e) => IdName(e['id'], e['fullName'])).toList();
  Future<List<Vehicle>> vehicles() async =>
      (await api.get('/api/master/vehicles') as List).map((e) => Vehicle.fromJson(e)).toList();
  Future<List<IdName>> warehouses() async =>
      (await api.get('/api/master/warehouses') as List).map((e) => IdName.fromJson(e)).toList();
  Future<List<FailureReason>> failureReasons() async =>
      (await api.get('/api/master/failure-reasons') as List).map((e) => FailureReason.fromJson(e)).toList();
}

class InvoiceRepository {
  InvoiceRepository(this.api);
  final ApiClient api;

  Future<List<InvoiceSummary>> list({DeliveryStatus? status, String? search}) async {
    final j = await api.get('/api/invoices', query: {'status': status?.api, 'search': search});
    return (j as List).map((e) => InvoiceSummary.fromJson(e)).toList();
  }

  /// Phase 1 — pull invoices from the ERP.
  Future<Map<String, dynamic>> importFromErp() async => Map<String, dynamic>.from(await api.post('/api/invoices/import'));

  /// Lines of one invoice with delivered / returned / remaining quantities.
  Future<List<InvoiceLine>> lines(int id) async {
    final j = await api.get('/api/invoices/$id');
    return (j['lines'] as List).map((e) => InvoiceLine.fromJson(e)).toList();
  }

  /// Partially delivered -> send these returned quantities again (lineId -> qty). It goes back to planning.
  Future<void> redeliver(int id, Map<int, double> qty, String note) => api.post('/api/invoices/$id/redeliver', {
        'lines': [
          for (final e in qty.entries) {'invoiceLineId': e.key, 'qty': e.value}
        ],
        'note': note.isEmpty ? null : note,
      });
}

class TripRepository {
  TripRepository(this.api);
  final ApiClient api;

  Future<List<TripSummary>> list({DateTime? date, TripStatus? status}) async {
    final j = await api.get('/api/trips', query: {'date': date == null ? null : apiDate(date), 'status': status?.api});
    return (j as List).map((e) => TripSummary.fromJson(e)).toList();
  }

  Future<TripDetail> get(int id) async => TripDetail.fromJson(await api.get('/api/trips/$id'));

  Future<TripDetail> create({
    required DateTime date,
    required int driverId,
    required int vehicleId,
    required int warehouseId,
    required List<int> invoiceIds,
  }) async =>
      TripDetail.fromJson(await api.post('/api/trips', {
        'tripDate': apiDate(date),
        'driverId': driverId,
        'vehicleId': vehicleId,
        'warehouseId': warehouseId,
        'invoiceIds': invoiceIds,
      }));

  Future<TripDetail> removeInvoice(int tripId, int invoiceId) async =>
      TripDetail.fromJson(await api.delete('/api/trips/$tripId/invoices/$invoiceId'));

  Future<TripDetail> reorder(int tripId, List<int> stopIds) async =>
      TripDetail.fromJson(await api.put('/api/trips/$tripId/stops/order', {'stopIdsInOrder': stopIds}));

  Future<void> cancel(int tripId) => api.post('/api/trips/$tripId/cancel');

  Future<void> autoAssign(DateTime date, int warehouseId) =>
      api.post('/api/trips/auto-assign', {'tripDate': apiDate(date), 'warehouseId': warehouseId});
}

class LoadingRepository {
  LoadingRepository(this.api);
  final ApiClient api;

  String _base(int tripId) => '/api/trips/$tripId/loading';

  Future<LoadingSheet> sheet(int tripId) async => LoadingSheet.fromJson(await api.get(_base(tripId)));
  Future<LoadingSheet> start(int tripId) async => LoadingSheet.fromJson(await api.post('${_base(tripId)}/start'));
  Future<LoadingSheet> scan(int tripId, String barcode) async =>
      LoadingSheet.fromJson(await api.post('${_base(tripId)}/scan', {'barcode': barcode, 'quantity': 1}));
  Future<LoadingSheet> setQty(int tripId, int itemId, double q) async =>
      LoadingSheet.fromJson(await api.put('${_base(tripId)}/qty', {'itemId': itemId, 'qtyLoaded': q}));
  Future<LoadingSheet> confirmWarehouse(int tripId) async =>
      LoadingSheet.fromJson(await api.post('${_base(tripId)}/confirm/warehouse'));
  Future<LoadingSheet> confirmDriver(int tripId) async =>
      LoadingSheet.fromJson(await api.post('${_base(tripId)}/confirm/driver'));
}

class SettlementRepository {
  SettlementRepository(this.api);
  final ApiClient api;

  String _base(int tripId) => '/api/trips/$tripId/settlement';

  Future<Settlement> get(int tripId) async => Settlement.fromJson(await api.get(_base(tripId)));
  Future<Settlement> confirmReturns(int tripId, Map<int, double> received) async =>
      Settlement.fromJson(await api.post('${_base(tripId)}/returns', {
        'items': received.entries.map((e) => {'itemId': e.key, 'qtyReceivedBack': e.value}).toList(),
      }));
  Future<Settlement> confirmMoney(int tripId) async => Settlement.fromJson(await api.post('${_base(tripId)}/money'));
  Future<Settlement> close(int tripId) async => Settlement.fromJson(await api.post('${_base(tripId)}/close'));
}

class DashboardRepository {
  DashboardRepository(this.api);
  final ApiClient api;

  Future<Dashboard> get() async => Dashboard.fromJson(await api.get('/api/dashboard'));
  Future<List<LivePosition>> live() async =>
      (await api.get('/api/dashboard/live') as List).map((e) => LivePosition.fromJson(e)).toList();
}

/// ERP integration log (admin / manager).
class IntegrationRepository {
  IntegrationRepository(this.api);
  final ApiClient api;

  Future<List<IntegrationLogEntry>> log({bool failedOnly = false}) async =>
      (await api.get('/api/integration/log', query: {'failedOnly': failedOnly ? 'true' : null}) as List)
          .map((e) => IntegrationLogEntry.fromJson(e))
          .toList();
}

/// Everything the driver app sends. Write calls go through the offline queue (see services/offline_queue.dart).
class DriverRepository {
  DriverRepository(this.api);
  final ApiClient api;

  Future<List<TripSummary>> myTrips() async =>
      (await api.get('/api/driver/trips') as List).map((e) => TripSummary.fromJson(e)).toList();
  Future<TripDetail> trip(int id) async => TripDetail.fromJson(await api.get('/api/driver/trips/$id'));
  Future<void> startTrip(int id) => api.post('/api/driver/trips/$id/start');
  Future<Settlement> endTrip(int id) async => Settlement.fromJson(await api.post('/api/driver/trips/$id/end'));
  Future<void> checkIn(int stopId, double? lat, double? lng) =>
      api.post('/api/driver/stops/$stopId/check-in', {'latitude': lat, 'longitude': lng});
  Future<void> checkOut(int stopId) => api.post('/api/driver/stops/$stopId/check-out');

  /// Returns the server transaction id.
  Future<int> recordDelivery(Map<String, dynamic> body) async =>
      (await api.post('/api/driver/deliveries', body))['transactionId'] as int;

  Future<void> uploadProof(int transactionId, Map<String, String> fields, List<int>? signaturePng, List<String> photoPaths) =>
      api.multipart('/api/driver/deliveries/$transactionId/proof',
          fields: fields,
          bytesFiles: signaturePng == null ? const {} : {'signature': signaturePng},
          pathFiles: {'photos': photoPaths});

  Future<void> recordCollection(Map<String, dynamic> body) => api.post('/api/driver/collections', body);

  Future<void> sendGps(List<Map<String, dynamic>> points) => api.post('/api/driver/gps', {'points': points});
}
