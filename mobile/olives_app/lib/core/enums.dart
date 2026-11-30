import 'package:flutter/material.dart';

// Names match the backend enums exactly (sent as strings).

/// Section 10 of the analysis document.
enum DeliveryStatus {
  pending('Pending', 'بانتظار التوزيع', Colors.grey),
  assigned('Assigned', 'تم التوزيع', Colors.blueGrey),
  preparing('Preparing', 'قيد التجهيز', Colors.amber),
  loaded('Loaded', 'تم التحميل', Colors.orange),
  outForDelivery('OutForDelivery', 'خرجت للتوصيل', Colors.blue),
  delivered('Delivered', 'تسليم كامل', Colors.green),
  partiallyDelivered('PartiallyDelivered', 'تسليم جزئي', Colors.teal),
  failedDelivery('FailedDelivery', 'لم يتم التسليم', Colors.red),
  rescheduled('Rescheduled', 'تم التأجيل', Colors.purple),
  returned('Returned', 'تم الإرجاع', Colors.brown),
  cancelled('Cancelled', 'ملغاة', Colors.black54);

  const DeliveryStatus(this.api, this.labelAr, this.color);
  final String api;
  final String labelAr;
  final Color color;

  /// English label, e.g. OutForDelivery → "Out for delivery".
  String get label => api.replaceAllMapped(RegExp(r'(?<=[a-z])([A-Z])'), (m) => ' ${m[1]!.toLowerCase()}');

  static DeliveryStatus from(String v) => values.firstWhere((e) => e.api == v, orElse: () => pending);
}

enum PaymentStatus {
  notCollected('NotCollected'),
  partiallyCollected('PartiallyCollected'),
  collected('Collected'),
  credit('Credit');

  const PaymentStatus(this.api);
  final String api;
  static PaymentStatus from(String v) => values.firstWhere((e) => e.api == v, orElse: () => notCollected);
}

enum TripStatus {
  draft('Draft'),
  assigned('Assigned'),
  loading('Loading'),
  loaded('Loaded'),
  inProgress('InProgress'),
  settling('Settling'),
  closed('Closed'),
  cancelled('Cancelled');

  const TripStatus(this.api);
  final String api;
  static TripStatus from(String v) => values.firstWhere((e) => e.api == v, orElse: () => draft);
}

enum PaymentMethod {
  cash('Cash', 'نقدي'),
  cheque('Cheque', 'شيك'),
  transfer('Transfer', 'تحويل'),
  credit('Credit', 'آجل');

  const PaymentMethod(this.api, this.labelAr);
  final String api;
  final String labelAr;
  static PaymentMethod from(String v) => values.firstWhere((e) => e.api == v, orElse: () => cash);
}

enum UserRole {
  admin('Admin'),
  dispatcher('Dispatcher'),
  warehouse('Warehouse'),
  accountant('Accountant'),
  driver('Driver'),
  manager('Manager');

  const UserRole(this.api);
  final String api;
  static UserRole from(String v) => values.firstWhere((e) => e.api == v, orElse: () => driver);

  // ---- What each role may DO. These mirror the backend's [Authorize(Roles = …)] exactly,
  // so the app never shows a button the server would answer with 403.

  /// Import from ERP, create trips, add/remove invoices, reorder stops, cancel trips.
  bool get canPlan => this == admin || this == dispatcher;

  /// Start preparing, count / scan items, confirm loading (warehouse side).
  bool get canLoad => this == warehouse;

  /// Confirm the returned goods at settlement.
  bool get canConfirmReturns => this == warehouse;

  /// Confirm the money handed in by the driver.
  bool get canConfirmMoney => this == accountant;

  /// Close a settled trip (results then go to the ERP).
  bool get canCloseTrip => this == accountant || this == admin;

  /// See the ERP integration log.
  bool get canViewErpLog => this == admin || this == manager;
}
