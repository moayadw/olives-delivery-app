import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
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
                // Hero: today's money + delivery progress
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.olive, AppColors.oliveDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Collected today', style: TextStyle(color: Colors.white.withAlpha(200))),
                    const SizedBox(height: 4),
                    Text(money(d.collectedToday),
                        style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 16),
                    Row(children: [
                      Text('Delivered', style: TextStyle(color: Colors.white.withAlpha(200))),
                      const Spacer(),
                      Text('${d.delivered} of ${d.totalInvoices} · ${d.deliveredPercent}%',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (d.deliveredPercent / 100).clamp(0, 1).toDouble(),
                        minHeight: 8,
                        backgroundColor: Colors.white.withAlpha(50),
                        color: Colors.white,
                      ),
                    ),
                  ]),
                ),
                // KPI grid — 2 columns
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 2.1,
                    children: [
                      StatTile(label: 'Total invoices', value: '${d.totalInvoices}', icon: Icons.receipt_long_rounded),
                      StatTile(
                          label: 'Out for delivery',
                          value: '${d.inDelivery}',
                          icon: Icons.local_shipping_rounded,
                          color: AppColors.info),
                      StatTile(
                          label: 'Partially delivered',
                          value: '${d.partial}',
                          icon: Icons.incomplete_circle_rounded,
                          color: Colors.teal),
                      StatTile(
                          label: 'Failed / returned',
                          value: '${d.failed}',
                          icon: Icons.cancel_rounded,
                          color: AppColors.danger),
                      StatTile(
                          label: 'Waiting',
                          value: '${d.pending}',
                          icon: Icons.hourglass_bottom_rounded,
                          color: Colors.blueGrey),
                      StatTile(
                          label: 'Vehicles on road',
                          value: '${d.activeVehicles}',
                          icon: Icons.directions_car_rounded,
                          color: AppColors.amber),
                    ],
                  ),
                ),
                SectionCard(
                  title: 'Driver performance today',
                  icon: Icons.emoji_events_outlined,
                  children: [
                    if (d.drivers.isEmpty) const Text('No drivers yet.', style: TextStyle(color: AppColors.muted)),
                    for (final dr in d.drivers)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: AppColors.oliveSoft,
                            child: Text(dr.name.isEmpty ? '?' : dr.name[0],
                                style: const TextStyle(color: AppColors.olive, fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(dr.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('${dr.trips} trip${dr.trips == 1 ? '' : 's'}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                            ]),
                          ),
                          Pill('${dr.delivered} delivered', AppColors.success),
                          const SizedBox(width: 6),
                          if (dr.failed > 0) Pill('${dr.failed} failed', AppColors.danger),
                        ]),
                      ),
                  ],
                ),
              ]),
            ),
    );
  }
}
