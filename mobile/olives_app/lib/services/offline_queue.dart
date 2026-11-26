import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../repositories/repositories.dart';

/// Section 09 — "work offline and sync when the connection is back".
///
/// One delivery at a customer = one [DeliveryPackage]: the result, the proof (POD) and the payment.
/// It is saved on the phone first, then sent. Every part carries a clientRequestId generated on the
/// phone, so sending the same package twice never creates two records on the server.
class DeliveryPackage {
  DeliveryPackage({
    required this.id,
    required this.invoiceNo,
    required this.delivery,
    this.proof,
    this.signatureBase64,
    this.photoPaths = const [],
    this.collection,
    this.transactionId,
    this.lastError,
  });

  final String id; // = delivery clientRequestId
  final String invoiceNo;
  final Map<String, dynamic> delivery;
  final Map<String, String>? proof;
  final String? signatureBase64;
  final List<String> photoPaths;
  final Map<String, dynamic>? collection;
  int? transactionId; // filled after step 1 succeeds
  String? lastError;

  Map<String, dynamic> toJson() => {
        'id': id,
        'invoiceNo': invoiceNo,
        'delivery': delivery,
        'proof': proof,
        'signatureBase64': signatureBase64,
        'photoPaths': photoPaths,
        'collection': collection,
        'transactionId': transactionId,
        'lastError': lastError,
      };

  factory DeliveryPackage.fromJson(Map<String, dynamic> j) => DeliveryPackage(
        id: j['id'],
        invoiceNo: j['invoiceNo'],
        delivery: Map<String, dynamic>.from(j['delivery']),
        proof: j['proof'] == null ? null : Map<String, String>.from(j['proof']),
        signatureBase64: j['signatureBase64'],
        photoPaths: (j['photoPaths'] as List).cast<String>(),
        collection: j['collection'] == null ? null : Map<String, dynamic>.from(j['collection']),
        transactionId: j['transactionId'],
        lastError: j['lastError'],
      );
}

class OfflineQueue extends ChangeNotifier {
  OfflineQueue(this._repo);

  static const _key = 'offline_delivery_queue';
  final DriverRepository _repo;
  final List<DeliveryPackage> _items = [];
  bool _syncing = false;
  Timer? _timer;

  List<DeliveryPackage> get items => List.unmodifiable(_items);
  int get pendingCount => _items.length;
  bool get isSyncing => _syncing;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      _items.addAll((jsonDecode(raw) as List).map((e) => DeliveryPackage.fromJson(e)));
    }
    // Retry every 30 seconds in case the connection came back.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => sync());
    notifyListeners();
  }

  /// Saves the package, then tries to send it right away.
  /// Throws [ApiException] only for business errors (e.g. "reason required") so the driver can fix them.
  /// Network errors are swallowed — the package stays queued.
  Future<bool> submit(DeliveryPackage p) async {
    _items.add(p);
    await _persist();
    notifyListeners();
    try {
      await _send(p);
      _items.remove(p);
      await _persist();
      notifyListeners();
      return true; // sent now
    } on ApiException catch (e) {
      if (e.isNetwork) return false; // saved, will sync later
      _items.remove(p); // invalid data — don't keep retrying
      await _persist();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> sync() async {
    if (_syncing || _items.isEmpty) return;
    _syncing = true;
    notifyListeners();
    for (final p in List.of(_items)) {
      try {
        await _send(p);
        _items.remove(p);
      } on ApiException catch (e) {
        p.lastError = e.message;
        if (e.isNetwork) break; // still offline — stop for now
      }
    }
    await _persist();
    _syncing = false;
    notifyListeners();
  }

  Future<void> _send(DeliveryPackage p) async {
    // 1) Result (idempotent by clientRequestId)
    p.transactionId ??= await _repo.recordDelivery(p.delivery);
    await _persist();

    // 2) Proof of delivery
    if (p.proof != null) {
      try {
        await _repo.uploadProof(
          p.transactionId!,
          p.proof!,
          p.signatureBase64 == null ? null : base64Decode(p.signatureBase64!),
          p.photoPaths,
        );
      } on ApiException catch (e) {
        if (e.statusCode != 409) rethrow; // 409 = already saved earlier → fine
      }
    }

    // 3) Payment (idempotent by clientRequestId)
    if (p.collection != null) await _repo.recordCollection(p.collection!);
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_items.map((e) => e.toJson()).toList()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
