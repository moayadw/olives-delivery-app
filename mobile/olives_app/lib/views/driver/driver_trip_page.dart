import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../models/models.dart';
import '../../providers/driver_providers.dart';
import '../../repositories/repositories.dart';
import '../../services/location_service.dart';
import '../../services/offline_queue.dart';
import '../office/loading_page.dart';
import '../widgets/common.dart';
import 'delivery_page.dart';

/// One trip for the driver. What it shows depends on the trip status:
/// Assigned/Loading → loading sheet · Loaded → Start · InProgress → stops · Settling → summary.
class DriverTripPage extends StatelessWidget {
  const DriverTripPage({super.key, required this.tripId});
  final int tripId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => DriverTripProvider(c.read<DriverRepository>(), c.read<GpsTracker>(), tripId)..load(),
      child: const _DriverTripView(),
    );
  }
}

class _DriverTripView extends StatelessWidget {
  const _DriverTripView();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DriverTripProvider>();
    final d = p.detail;
    final status = p.status;

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const BrandHeader(),
        title: Text(d?.trip.tripNo ?? 'Trip'),
        actions: [
          if (status != null)
            Padding(
              padding: const EdgeInsets.all(12),
              // White backing so the coloured chip stays readable on the green header.
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: TripStatusChip(status),
              ),
            ),
        ],
      ),
      body: AsyncBody(
        busy: p.busy,
        error: p.error,
        hasData: d != null,
        onRetry: p.load,
        child: d == null
            ? const SizedBox()
            : RefreshIndicator(
                onRefresh: p.load,
                child: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
                  SectionCard(title: 'Trip', children: [
                    InfoRow('Vehicle', d.trip.vehiclePlate),
                    InfoRow('Load from', d.trip.warehouse),
                    InfoRow('Customers / invoices', '${d.trip.customerCount} / ${d.trip.invoiceCount}'),
                    InfoRow('Weight', '${qty(d.trip.totalWeightKg)} kg'),
                  ]),
                  if (status == TripStatus.settling || status == TripStatus.closed)
                    const SectionCard(title: 'Trip ended', children: [
                      Text('Hand the returned goods to the warehouse and the money to the accountant.'),
                    ]),
                  for (final s in d.stops) _StopCard(stop: s, inProgress: status == TripStatus.inProgress),
                ]),
              ),
      ),
      bottomNavigationBar: d == null ? null : _BottomAction(status: status!, tripId: d.trip.id),
    );
  }
}

class _StopCard extends StatelessWidget {
  const _StopCard({required this.stop, required this.inProgress});
  final TripStop stop;
  final bool inProgress;

  @override
  Widget build(BuildContext context) {
    final p = context.read<DriverTripProvider>();
    final c = stop.customer;
    // Deliveries saved on the phone but not synced yet still count as done here.
    final queued = context.watch<OfflineQueue>().items.map((e) => e.delivery['invoiceId']).toSet();
    bool done(TripInvoice i) => i.isDone || queued.contains(i.invoiceId);
    final allDone = stop.invoices.every(done);

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              backgroundColor: stop.isDone ? Colors.green : null,
              child: stop.isDone ? const Icon(Icons.check, color: Colors.white) : Text('${stop.sequence}'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(c.address, style: const TextStyle(fontSize: 12)),
              ]),
            ),
            // Call the customer / open on the map (section 09)
            IconButton(
              icon: const Icon(Icons.phone),
              onPressed: c.phone.isEmpty ? null : () => launchUrl(Uri.parse('tel:${c.phone}')),
            ),
            IconButton(
              icon: const Icon(Icons.navigation_outlined),
              onPressed: c.lat == null
                  ? null
                  : () => launchUrl(
                        Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${c.lat},${c.lng}'),
                        mode: LaunchMode.externalApplication,
                      ),
            ),
          ]),
          const Divider(),
          for (final inv in stop.invoices)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('#${inv.erpInvoiceNo} · ${money(inv.isDone ? inv.totalValue : inv.valueToDeliver)}'),
              subtitle: Text(inv.paymentType.labelAr),
              trailing: inv.isDone
                  ? StatusChip(inv.deliveryStatus)
                  : queued.contains(inv.invoiceId)
                      ? const Chip(avatar: Icon(Icons.cloud_off, size: 16), label: Text('Saved · not synced'))
                      : FilledButton.tonal(
                          onPressed: !inProgress || stop.checkInAt == null
                              ? null
                              : () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (_) => DeliveryPage(invoice: inv, customerName: c.name)),
                                  );
                                  await p.load();
                                },
                          child: const Text('Deliver'),
                        ),
            ),
          if (inProgress && !stop.isDone)
            Align(
              alignment: Alignment.centerRight,
              child: stop.checkInAt == null
                  ? FilledButton.icon(
                      icon: const Icon(Icons.login),
                      label: const Text('Arrived (check in)'),
                      onPressed: p.busy ? null : () => p.checkIn(stop),
                    )
                  : OutlinedButton.icon(
                      icon: const Icon(Icons.logout),
                      label: const Text('Leave (check out)'),
                      onPressed: !allDone || p.busy ? null : () => p.checkOut(stop),
                    ),
            ),
        ]),
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({required this.status, required this.tripId});
  final TripStatus status;
  final int tripId;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DriverTripProvider>();
    Widget? button;

    switch (status) {
      case TripStatus.assigned:
      case TripStatus.loading:
        button = FilledButton.icon(
          icon: const Icon(Icons.inventory_2_outlined),
          label: const Text('Loading sheet'),
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => LoadingPage(tripId: tripId, asDriver: true)),
            );
            await p.load();
          },
        );
      case TripStatus.loaded:
        button = FilledButton.icon(
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start trip'),
          onPressed: p.busy ? null : p.start,
        );
      case TripStatus.inProgress:
        button = FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.deepOrange),
          icon: const Icon(Icons.flag),
          label: const Text('End trip'),
          onPressed: !p.allStopsDone || p.busy
              ? null
              : () async {
                  if (!await confirmDialog(context, 'End trip?', 'Go back to the warehouse for settlement.')) return;
                  await p.end();
                },
        );
      default:
        button = null;
    }

    final tracking = context.watch<GpsTracker>().isTracking;
    if (button == null) return const SizedBox.shrink();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (tracking)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('📍 Live location is being shared with the office', style: TextStyle(fontSize: 12)),
            ),
          SizedBox(width: double.infinity, child: button),
        ]),
      ),
    );
  }
}
