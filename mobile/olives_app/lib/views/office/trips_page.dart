import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'trip_detail_page.dart';

/// The trips list used by every office role. It reads the nearest [TripsProvider].
/// [pageFor] decides what opens on tap: the trip detail (default), or straight into the
/// loading sheet / settlement for the warehouse and accountant work queues.
class TripsPage extends StatelessWidget {
  const TripsPage({super.key, this.pageFor, this.emptyText = 'No trips for this date.'});
  final Widget Function(TripSummary trip)? pageFor;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<TripsProvider>();
    return Column(children: [
      // Date filter as two chips: pick a day, or all dates.
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Row(children: [
          ActionChip(
            avatar: const Icon(Icons.calendar_today_rounded, size: 16),
            label: Text(p.date == null ? 'Pick a date' : dateText(p.date)),
            backgroundColor: p.date == null ? null : AppColors.oliveSoft,
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: p.date ?? DateTime.now(),
                firstDate: DateTime(2024),
                lastDate: DateTime.now().add(const Duration(days: 60)),
              );
              if (d != null) p.setDate(d);
            },
          ),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('All dates'), selected: p.date == null, onSelected: (_) => p.setDate(null)),
          const Spacer(),
          Text('${p.trips.length} trip${p.trips.length == 1 ? '' : 's'}',
              style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
        ]),
      ),
      NewAlertBanner(message: p.alert, onClose: p.dismissAlert),
      Expanded(
        child: AsyncBody(
          busy: p.busy,
          error: p.error,
          hasData: p.trips.isNotEmpty || !p.busy,
          onRetry: p.load,
          child: RefreshIndicator(
            onRefresh: p.load,
            child: p.trips.isEmpty
                ? ListView(children: [
                    const SizedBox(height: 60),
                    EmptyState(icon: Icons.local_shipping_outlined, title: emptyText, message: 'Pull down to refresh.'),
                  ])
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 4, bottom: 16),
                    itemCount: p.trips.length,
                    itemBuilder: (_, i) => FadeSlideIn(
                      key: ValueKey(p.trips[i].id),
                      index: i,
                      child: _TripCard(
                        trip: p.trips[i],
                        onTap: () async {
                          final t = p.trips[i];
                          await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => pageFor?.call(t) ?? TripDetailPage(tripId: t.id)),
                          );
                          await p.load();
                        },
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }
}

/// One trip in a list: status stripe, number + status, who/what/where, and the key figures.
class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip, required this.onTap});
  final TripSummary trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = trip;
    return Card(
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 5, color: TripStatusChip.colorOf(t.status)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(t.tripNo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    TripStatusChip(t.status),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 14, runSpacing: 4, children: [
                    MetaItem(Icons.person_outline, t.driverName),
                    MetaItem(Icons.local_shipping_outlined, t.vehiclePlate),
                    MetaItem(Icons.warehouse_outlined, t.warehouse),
                  ]),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(10)),
                    child: Row(children: [
                      _Figure('${t.customerCount}', 'customers'),
                      _Figure('${t.invoiceCount}', 'invoices'),
                      _Figure(qty(t.totalWeightKg), 'kg'),
                      Expanded(
                        flex: 2,
                        child: Text(money(t.totalValue),
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      ),
                    ]),
                  ),
                  if (!DateUtils.isSameDay(t.tripDate, DateTime.now())) ...[
                    const SizedBox(height: 6),
                    MetaItem(Icons.event_outlined, dateText(t.tripDate)),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
      );
}

/// A trips tab with its own [TripsProvider] — used for work queues, so one shell can have
/// several trip lists (e.g. the warehouse's "To load" and "Returns") without clashing.
class TripQueueTab extends StatelessWidget {
  const TripQueueTab(
      {super.key, required this.statuses, required this.pageFor, required this.emptyText, this.alertFor});
  final Set<TripStatus> statuses;
  final Widget Function(TripSummary trip) pageFor;
  final String emptyText;

  /// Optional "new trip in this queue" banner text.
  final String Function(List<TripSummary> fresh)? alertFor;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      // Work queues show every date by default: a trip from yesterday still needs loading / settling.
      create: (c) =>
          TripsProvider(c.read<TripRepository>(), statuses: statuses, allDates: true, alertFor: alertFor)..load(),
      child: TripsPage(pageFor: pageFor, emptyText: emptyText),
    );
  }
}
