import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../providers/office_providers.dart';
import '../widgets/common.dart';
import 'settlement_page.dart';

/// Accountant — closed trips of a day with their amounts (delivered, credit, collected).
class CollectionsPage extends StatelessWidget {
  const CollectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<CollectionsProvider>();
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
                lastDate: DateTime.now(),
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
          hasData: p.rows.isNotEmpty || !p.busy,
          onRetry: p.load,
          child: RefreshIndicator(
            onRefresh: p.load,
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              SectionCard(title: 'Totals', children: [
                InfoRow('Closed trips', '${p.rows.length}'),
                InfoRow('Delivered value', money(p.totalDelivered)),
                InfoRow('Credit sales (آجل)', money(p.totalCredit)),
                InfoRow('Collected', money(p.totalCollected), bold: true),
              ]),
              if (p.rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('No closed trips for this date.')),
                ),
              for (final r in p.rows)
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    title: Text(r.trip.tripNo, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${r.trip.driverName} · ${dateText(r.trip.tripDate)}\n'
                        'Delivered ${money(r.settlement.deliveredValue)} · Credit ${money(r.settlement.creditSales)}'),
                    isThreeLine: true,
                    trailing: Text(money(r.settlement.collectedAmount),
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => SettlementPage(tripId: r.trip.id)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    ]);
  }
}
