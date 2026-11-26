import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../providers/auth_provider.dart';
import '../../providers/driver_providers.dart';
import '../../repositories/repositories.dart';
import '../../services/offline_queue.dart';
import '../widgets/common.dart';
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
        title: Text('Hi, ${user.fullName.split(' ').first}'),
        actions: [
          if (queue.pendingCount > 0)
            TextButton.icon(
              onPressed: queue.isSyncing ? null : queue.sync,
              icon: queue.isSyncing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cloud_upload_outlined),
              label: Text('${queue.pendingCount} to sync'),
            ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              if (queue.pendingCount > 0 &&
                  !await confirmDialog(context, 'Unsent deliveries',
                      'You have ${queue.pendingCount} delivery record(s) not sent yet. Sign out anyway?')) {
                return;
              }
              if (context.mounted) await context.read<AuthProvider>().logout();
            },
          ),
        ],
      ),
      body: AsyncBody(
        busy: p.busy,
        error: p.error,
        hasData: p.trips.isNotEmpty || !p.busy,
        onRetry: p.load,
        child: RefreshIndicator(
          onRefresh: p.load,
          child: p.active.isEmpty
              ? ListView(children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No trips assigned to you.')),
                ])
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: p.active.length,
                  itemBuilder: (_, i) {
                    final t = p.active[i];
                    return Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(12),
                        leading: const CircleAvatar(child: Icon(Icons.local_shipping)),
                        title: Row(children: [
                          Expanded(child: Text(t.tripNo, style: const TextStyle(fontWeight: FontWeight.bold))),
                          TripStatusChip(t.status),
                        ]),
                        subtitle: Text(
                          '${dateText(t.tripDate)} · ${t.vehiclePlate} · ${t.warehouse}\n'
                          '${t.customerCount} customers · ${t.invoiceCount} invoices',
                        ),
                        isThreeLine: true,
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => DriverTripPage(tripId: t.id)),
                          );
                          await p.load();
                        },
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
