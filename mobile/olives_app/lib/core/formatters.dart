import 'package:intl/intl.dart';

final _money = NumberFormat('#,##0.000');
final _qty = NumberFormat('#,##0.##');
final _date = DateFormat('dd/MM/yyyy');
final _dateTime = DateFormat('dd/MM/yyyy HH:mm');
final _apiDate = DateFormat('yyyy-MM-dd');

String money(num v) => '${_money.format(v)} JD';
String qty(num v) => _qty.format(v);
String dateText(DateTime? d) => d == null ? '—' : _date.format(d.toLocal());
String dateTimeText(DateTime? d) => d == null ? '—' : _dateTime.format(d.toLocal());

/// DateOnly on the backend → "yyyy-MM-dd".
String apiDate(DateTime d) => _apiDate.format(d);

double toDouble(dynamic v) => v == null ? 0 : (v as num).toDouble();
DateTime? toDate(dynamic v) => v == null ? null : DateTime.parse(v as String);
