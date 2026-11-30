import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/driver_providers.dart';
import '../../repositories/repositories.dart';
import '../../services/offline_queue.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'driver_trip_page.dart';

/// Section 09 — driver app home: today's trips.
class DriverHomePage extends StatelessWidget {
  const DriverHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => DriverTripsProvider(c.read<DriverRepository>())..load(),
      child: const _DriverHomeView(),
    );
  }
}

class _DriverHomeView extends StatelessWidget {
  const _DriverHomeView();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DriverTripsProvider>();
    final user = context.watch<AuthProvider>().user!;
    final queue = context.watch<OfflineQueue>();

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const BrandHeader(),
        toolbarHeight: 72,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FadeSlideIn(offset: 10, child: Text('Hi, ${user.fullName.split(' ').first} 👋')),
          Text(dateText(DateTime.now()),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.white70)),
        ]),
        actions: [
          UserMenu(
            name: user.fullName,
            role: 'Driver',
            // Warn before signing out if deliveries are still only on the phone.
            onSignOut: () async {
              if (queue.pendingCount > 0 &&
                  !await confirmDialog(context, 'Unsent deliveries',
                      'You have ${queue.pendingCount} delivery record(s) not sent yet. Sign out anyway?')) {
                return;
              }
              if (context.mounted) await context.read<AuthProvider>().logout();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: AsyncBody(
        busy: p.busy,
        error: p.error,
        hasData: p.trips.isNotEmpty || !p.busy,
        onRetry: p.load,
        child: RefreshIndicator(
          onRefresh: p.load,
          child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
            NewAlertBanner(message: p.alert, onClose: p.dismissAlert),
            AnimatedSize(
              duration: Motion.medium,
              curve: Motion.curve,
              child: queue.pendingCount > 0 ? _SyncBanner(queue: queue) : const SizedBox(width: double.infinity),
            ),
            if (p.active.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: EmptyState(
                  icon: Icons.local_shipping_outlined,
                  title: 'No trips assigned to you',
                  message: 'When the dispatcher plans your trip, it appears here. Pull down to refresh.',
                ),
              ),
            for (final (i, t) in p.active.indexed)
              FadeSlideIn(
                key: ValueKey(t.id),
                index: i,
                child: _DriverTripCard(
                  trip: t,
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => DriverTripPage(tripId: t.id)));
                    await p.load();
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Amber banner: deliveries saved on the phone that haven't reached the server yet.
class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.queue});
  final OfflineQueue queue;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(color: AppColors.amber.withAlpha(26), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.cloud_off_rounded, color: AppColors.amber),
        const SizedBox(width: 10),
        Expanded(
          child: Text('${queue.pendingCount} delivery record(s) waiting to sync',
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        TextButton.icon(
          onPressed: queue.isSyncing ? null : queue.sync,
          icon: queue.isSyncing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync_rounded),
          label: const Text('Sync now'),
        ),
      ]),
    );
  }
}

/// A trip for the driver: big, easy to tap, with the figures that matter on the road.
class _DriverTripCard extends StatelessWidget {
  const _DriverTripCard({required this.trip, required this.onTap});
  final TripSummary trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = trip;
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(colors: [AppColors.olive, AppColors.oliveDark]),
                  boxShadow: [
                    BoxShadow(color: AppColors.olive.withAlpha(60), blurRadius: 10, offset: const Offset(0, 4))
                  ],
                ),
                child: const Icon(Icons.local_shipping_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.tripNo, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  Text(dateText(t.tripDate), style: const TextStyle(color: AppColors.muted)),
                ]),
              ),
              TripStatusChip(t.status),
            ]),
            const SizedBox(height: 14),
            Wrap(spacing: 16, runSpacing: 6, children: [
              MetaItem(Icons.local_shipping_outlined, t.vehiclePlate),
              MetaItem(Icons.warehouse_outlined, t.warehouse),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: StatTile(label: 'Customers', value: '${t.customerCount}', icon: Icons.storefront_outlined)),
              const SizedBox(width: 10),
              Expanded(
                  child: StatTile(label: 'Invoices', value: '${t.invoiceCount}', icon: Icons.receipt_long_outlined)),
            ]),
            const SizedBox(height: 12),
            const Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              Text('Open trip', style: TextStyle(color: AppColors.olive, fontWeight: FontWeight.w700)),
              Icon(Icons.chevron_right_rounded, color: AppColors.olive),
            ]),
          ]),
        ),
      ),
    );
  }
}
