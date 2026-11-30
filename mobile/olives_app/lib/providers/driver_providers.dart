import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:signature/signature.dart';
import 'package:uuid/uuid.dart';

import '../core/enums.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';
import '../services/location_service.dart';
import '../services/offline_queue.dart';
import 'base.dart';

const _uuid = Uuid();

// ---------------- My trips ----------------
/// Also checks every 30 s for newly assigned trips (incl. redeliveries) and raises [alert].
class DriverTripsProvider extends ChangeNotifier with AsyncState, NewItemsWatch {
  DriverTripsProvider(this._repo) {
    watch(_poll);
  }
  final DriverRepository _repo;

  List<TripSummary> trips = [];

  List<TripSummary> get active => trips.where((t) => t.status != TripStatus.closed).toList();

  Future<void> load() => run(() async {
        trips = await _repo.myTrips();
        _noteNew();
      });

  /// Quiet refresh: no spinner, errors ignored (the next tick tries again).
  Future<void> _poll() async {
    if (busy) return;
    try {
      trips = await _repo.myTrips();
      _noteNew();
      safeNotify();
    } catch (_) {}
  }

  void _noteNew() => noteIds<TripSummary>(
      active,
      (t) => t.id,
      (f) => f.length == 1
          ? 'New trip ${f.first.tripNo} — go to ${f.first.warehouse} to load it.'
          : '${f.length} new trips — go to the warehouse to load them.');

  @override
  void dispose() {
    stopWatching();
    super.dispose();
  }
}

// ---------------- One trip: start, stops, check-in/out, end ----------------
class DriverTripProvider extends ChangeNotifier with AsyncState {
  DriverTripProvider(this._repo, this._gps, this.tripId);
  final DriverRepository _repo;
  final GpsTracker _gps;
  final int tripId;

  TripDetail? detail;
  Settlement? settlement;

  TripStatus? get status => detail?.trip.status;
  bool get allStopsDone => detail != null && detail!.stops.every((s) => s.invoices.every((i) => i.isDone));

  Future<void> load() => run(() async {
        detail = await _repo.trip(tripId);
        if (status == TripStatus.inProgress) _gps.start();
      });

  Future<void> start() async {
    final ok = await run(() => _repo.startTrip(tripId));
    if (ok) {
      _gps.start();
      await load();
    }
  }

  Future<void> checkIn(TripStop stop) async {
    final ok = await run(() async {
      // Send GPS if we can get it quickly; check-in still works without it
      // (the server decides whether distance is enforced — Delivery:EnforceCheckInRadius).
      double? lat, lng;
      try {
        final p = await LocationService.current().timeout(const Duration(seconds: 8));
        lat = p.latitude;
        lng = p.longitude;
      } catch (_) {}
      await _repo.checkIn(stop.id, lat, lng);
    });
    if (ok) await load();
  }

  Future<void> checkOut(TripStop stop) async {
    final ok = await run(() => _repo.checkOut(stop.id));
    if (ok) await load();
  }

  Future<void> end() async {
    final ok = await run(() async => settlement = await _repo.endTrip(tripId));
    if (ok) {
      _gps.stop();
      await load();
    }
  }
}

// ---------------- Delivery at the customer (sections 09, 11, 12) ----------------
/// One form = one invoice: result, quantities, proof of delivery and payment.
class DeliveryFormProvider extends ChangeNotifier with AsyncState {
  DeliveryFormProvider({
    required MasterDataRepository master,
    required OfflineQueue queue,
    required this.invoice,
  })  : _master = master,
        _queue = queue {
    for (final l in invoice.lines) {
      deliveredControllers[l.id] = TextEditingController(text: _fmt(l.qtyRemaining));
    }
    amountController.text = deliveredValue.toStringAsFixed(3); // a redelivery only charges the resent items
    for (final c in deliveredControllers.values) {
      c.addListener(_recalcAmount);
    }
  }

  final MasterDataRepository _master;
  final OfflineQueue _queue;
  final TripInvoice invoice;

  // Result
  DeliveryStatus result = DeliveryStatus.delivered;
  final Map<int, TextEditingController> deliveredControllers = {};
  List<FailureReason> reasons = [];
  int? reasonId;
  DateTime? rescheduleTo;
  final notesController = TextEditingController();

  // Proof of delivery
  final receiverController = TextEditingController();
  final signatureController = SignatureController(penStrokeWidth: 3, penColor: Colors.black);
  final List<String> photoPaths = [];

  // Payment
  PaymentMethod method = PaymentMethod.cash;
  final amountController = TextEditingController();
  final chequeNoController = TextEditingController();
  final transferRefController = TextEditingController();

  /// True when the package was saved offline (not sent yet).
  bool savedOffline = false;

  bool get isCredit => invoice.paymentType == PaymentMethod.credit;
  bool get somethingDelivered => result == DeliveryStatus.delivered || result == DeliveryStatus.partiallyDelivered;
  bool get needsReason => result != DeliveryStatus.delivered;
  bool get needsProof => somethingDelivered;
  bool get needsPayment => somethingDelivered && !isCredit;

  List<FailureReason> get reasonsForResult => reasons.where((r) {
        switch (result) {
          case DeliveryStatus.rescheduled:
            return r.type == 'Postponement';
          case DeliveryStatus.partiallyDelivered:
            return r.type == 'Return' || r.type == 'Rejection';
          default:
            return r.type == 'Rejection';
        }
      }).toList();

  double qtyDeliveredOf(InvoiceLine l) =>
      result == DeliveryStatus.delivered ? l.qtyRemaining : double.tryParse(deliveredControllers[l.id]!.text) ?? 0;

  double get deliveredValue => invoice.lines.fold(0, (s, l) => s + l.valueOf(qtyDeliveredOf(l)));

  Future<void> load() => run(() async => reasons = await _master.failureReasons());

  void setResult(DeliveryStatus r) {
    result = r;
    reasonId = null;
    _recalcAmount();
    notifyListeners();
  }

  void setReason(int? id) {
    reasonId = id;
    notifyListeners();
  }

  void setRescheduleDate(DateTime d) {
    rescheduleTo = d;
    notifyListeners();
  }

  void setMethod(PaymentMethod m) {
    method = m;
    notifyListeners();
  }

  Future<void> addPhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 60, maxWidth: 1600);
    if (picked != null) {
      photoPaths.add(picked.path);
      notifyListeners();
    }
  }

  void removePhoto(String path) {
    photoPaths.remove(path);
    notifyListeners();
  }

  void _recalcAmount() {
    amountController.text = deliveredValue.toStringAsFixed(3);
  }

  /// Checks on the phone first, so the driver sees mistakes before anything is saved.
  String? validate() {
    if (needsReason && reasonId == null) return 'Choose a reason.';
    if (result == DeliveryStatus.rescheduled && rescheduleTo == null) return 'Choose the new delivery date.';
    if (result == DeliveryStatus.partiallyDelivered) {
      for (final l in invoice.lines) {
        final d = double.tryParse(deliveredControllers[l.id]!.text);
        if (d == null || d < 0 || d > l.qtyRemaining) return '${l.itemName}: delivered must be 0–${_fmt(l.qtyRemaining)}.';
      }
      final total = invoice.lines.fold<double>(0, (s, l) => s + qtyDeliveredOf(l));
      final remaining = invoice.lines.fold<double>(0, (s, l) => s + l.qtyRemaining);
      if (total == 0) return 'Nothing delivered — choose "Not delivered".';
      if (total == remaining) return 'Everything delivered — choose "Delivered".';
    }
    if (needsProof) {
      if (receiverController.text.trim().isEmpty) return 'Enter the name of the person who received the goods.';
      if (signatureController.isEmpty) return 'The customer must sign.';
    }
    if (needsPayment) {
      final a = double.tryParse(amountController.text);
      if (a == null || a < 0) return 'Enter a valid amount.';
      if (a > deliveredValue + 0.001) return 'Amount is more than the delivered value.';
      if (method == PaymentMethod.cheque && chequeNoController.text.trim().isEmpty) return 'Enter the cheque number.';
    }
    return null;
  }

  /// Builds the package and hands it to the offline queue. Returns true when finished (sent or saved).
  Future<bool> submit() async {
    final problem = validate();
    if (problem != null) {
      await run(() async => throw Exception(problem));
      return false;
    }

    return run(() async {
      final now = DateTime.now().toUtc();
      double? lat, lng;
      try {
        final p = await LocationService.current();
        lat = p.latitude;
        lng = p.longitude;
      } catch (_) {/* GPS is optional for the record itself */}

      final id = _uuid.v4();
      final delivery = <String, dynamic>{
        'clientRequestId': id,
        'invoiceId': invoice.invoiceId,
        'result': result.api,
        'lines': invoice.lines
            .map((l) => {
                  'invoiceLineId': l.id,
                  'qtyDelivered': qtyDeliveredOf(l),
                  'qtyReturned': l.qtyRemaining - qtyDeliveredOf(l),
                  'returnReasonId': reasonId,
                })
            .toList(),
        'failureReasonId': reasonId,
        'rescheduledTo': rescheduleTo?.toUtc().toIso8601String(),
        'notes': notesController.text.trim().isEmpty ? null : notesController.text.trim(),
        'performedAt': now.toIso8601String(),
        'latitude': lat,
        'longitude': lng,
      };

      Map<String, String>? proof;
      String? signature;
      if (needsProof) {
        final png = await signatureController.toPngBytes();
        signature = png == null ? null : base64Encode(png);
        proof = {
          'receiverName': receiverController.text.trim(),
          'deliveredAt': now.toIso8601String(),
          if (lat != null) 'lat': lat.toString(),
          if (lng != null) 'lng': lng.toString(),
          'otpVerified': 'false',
        };
      }

      Map<String, dynamic>? collection;
      final amount = double.tryParse(amountController.text) ?? 0;
      if (needsPayment && amount > 0) {
        collection = {
          'clientRequestId': _uuid.v4(),
          'invoiceId': invoice.invoiceId,
          'method': method.api,
          'amount': amount,
          'chequeNo': method == PaymentMethod.cheque ? chequeNoController.text.trim() : null,
          'transferRef': method == PaymentMethod.transfer ? transferRefController.text.trim() : null,
          'collectedAt': now.toIso8601String(),
        };
      }

      final sentNow = await _queue.submit(DeliveryPackage(
        id: id,
        invoiceNo: invoice.erpInvoiceNo,
        delivery: delivery,
        proof: proof,
        signatureBase64: signature,
        photoPaths: List.of(photoPaths),
        collection: collection,
      ));
      savedOffline = !sentNow;
    });
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in deliveredControllers.values) {
      c.dispose();
    }
    notesController.dispose();
    receiverController.dispose();
    signatureController.dispose();
    amountController.dispose();
    chequeNoController.dispose();
    transferRefController.dispose();
    super.dispose();
  }
}

/// Scanner screen state (barcode verification during loading).
class ScannerProvider extends ChangeNotifier {
  String? lastCode;
  DateTime _last = DateTime(2000);

  /// Debounce: the camera reports the same code many times per second.
  bool accept(String code) {
    final now = DateTime.now();
    if (code == lastCode && now.difference(_last).inMilliseconds < 1500) return false;
    lastCode = code;
    _last = now;
    notifyListeners();
    return true;
  }
}
