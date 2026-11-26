import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../providers/office_providers.dart';
import '../widgets/common.dart';

/// Section 13 — dashboard KPIs and driver performance. Live positions are in [LiveMapPage].
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DashboardProvider>();
    final d = p.data;
    return AsyncBody(
      busy: p.busy,
      error: p.error,
      hasData: d != null,
      onRetry: p.load,
      child: d == null
          ? const SizedBox()
          : RefreshIndicator(
              onRefresh: p.load,
              child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    _Kpi('Total invoices', '${d.totalInvoices}', Icons.receipt_long),
                    _Kpi('Delivered', '${d.delivered} (${d.deliveredPercent}%)', Icons.check_circle, Colors.green),
                    _Kpi('Partial', '${d.partial}', Icons.incomplete_circle, Colors.teal),
                    _Kpi('Failed', '${d.failed}', Icons.cancel, Colors.red),
                    _Kpi('Out for delivery', '${d.inDelivery}', Icons.local_shipping, Colors.blue),
                    _Kpi('Waiting', '${d.pending}', Icons.hourglass_empty, Colors.grey),
                    _Kpi('Collected today', money(d.collectedToday), Icons.payments, Colors.indigo),
                    _Kpi('Vehicles on road', '${d.activeVehicles}', Icons.directions_car, Colors.orange),
                  ]),
                ),
                SectionCard(
                  title: 'Driver performance (today)',
                  children: [
                    for (final dr in d.drivers)
                      InfoRow(dr.name, '${dr.trips} trips · ${dr.delivered} delivered · ${dr.failed} failed'),
                  ],
                ),
              ]),
            ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value, this.icon, [this.color]);
  final String label;
  final String value;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 170,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: c),
            const SizedBox(height: 6),
            Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: c)),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ),
    );
  }
}
