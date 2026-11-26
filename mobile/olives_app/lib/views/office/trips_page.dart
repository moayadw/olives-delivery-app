import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../models/models.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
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
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Row(children: [
          const Icon(Icons.event),
          const SizedBox(width: 8),
          Text(p.date == null ? 'All dates' : dateText(p.date)),
          const Spacer(),
          TextButton(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: p.date ?? DateTime.now(),
                firstDate: DateTime(2024),
                lastDate: DateTime.now().add(const Duration(days: 60)),
              );
              if (d != null) p.setDate(d);
            },
            child: const Text('Change'),
          ),
          TextButton(onPressed: () => p.setDate(null), child: const Text('All')),
        ]),
      ),
      Expanded(
        child: AsyncBody(
          busy: p.busy,
          error: p.error,
          hasData: p.trips.isNotEmpty || !p.busy,
          onRetry: p.load,
          child: p.trips.isEmpty
              ? Center(child: Text(emptyText))
              : RefreshIndicator(
                  onRefresh: p.load,
                  child: ListView.builder(
                    itemCount: p.trips.length,
                    itemBuilder: (_, i) {
                      final t = p.trips[i];
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: ListTile(
                          title: Row(children: [
                            Expanded(child: Text(t.tripNo, style: const TextStyle(fontWeight: FontWeight.bold))),
                            TripStatusChip(t.status),
                          ]),
                          subtitle: Text(
                            '${t.driverName} · ${t.vehiclePlate} · ${t.warehouse}\n'
                            '${t.customerCount} customers · ${t.invoiceCount} invoices · '
                            '${qty(t.totalWeightKg)} kg · ${money(t.totalValue)}',
                          ),
                          isThreeLine: true,
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => pageFor?.call(t) ?? TripDetailPage(tripId: t.id)),
                            );
                            await p.load();
                          },
                        ),
                      );
                    },
                  ),
                ),
        ),
      ),
    ]);
  }
}

/// A trips tab with its own [TripsProvider] — used for work queues, so one shell can have
/// several trip lists (e.g. the warehouse's "To load" and "Returns") without clashing.
class TripQueueTab extends StatelessWidget {
  const TripQueueTab({super.key, required this.statuses, required this.pageFor, required this.emptyText});
  final Set<TripStatus> statuses;
  final Widget Function(TripSummary trip) pageFor;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      // Work queues show every date by default: a trip from yesterday still needs loading / settling.
      create: (c) => TripsProvider(c.read<TripRepository>(), statuses: statuses, allDates: true)..load(),
      child: TripsPage(pageFor: pageFor, emptyText: emptyText),
    );
  }
}
