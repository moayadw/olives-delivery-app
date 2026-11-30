import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../models/models.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
import 'trip_detail_page.dart';

/// Manual assignment (Phase 1): the dispatcher picks driver, vehicle, warehouse and date.
class CreateTripPage extends StatelessWidget {
  const CreateTripPage({super.key, required this.invoices});
  final List<InvoiceSummary> invoices;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => CreateTripProvider(c.read<MasterDataRepository>(), c.read<TripRepository>(), invoices)..load(),
      child: const _CreateTripView(),
    );
  }
}

class _CreateTripView extends StatelessWidget {
  const _CreateTripView();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<CreateTripProvider>();
    return Scaffold(
      appBar: AppBar(flexibleSpace: const BrandHeader(), title: const Text('New trip')),
      body: AsyncBody(
        busy: p.busy,
        error: p.error,
        hasData: p.drivers.isNotEmpty,
        onRetry: p.load,
        child: ListView(padding: const EdgeInsets.only(bottom: 100), children: [
          SectionCard(title: 'Trip definition · تعريف الرحلة', children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: const Text('Trip date'),
              subtitle: Text(dateText(p.tripDate)),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: p.tripDate,
                  firstDate: DateTime.now().subtract(const Duration(days: 1)),
                  lastDate: DateTime.now().add(const Duration(days: 30)),
                );
                if (d != null) p.setDate(d);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: p.driverId,
              decoration: const InputDecoration(labelText: 'Driver · المندوب'),
              items: [for (final d in p.drivers) DropdownMenuItem(value: d.id, child: Text(d.name))],
              onChanged: p.setDriver,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: p.vehicleId,
              decoration: const InputDecoration(labelText: 'Vehicle · المركبة'),
              items: [
                for (final v in p.vehicles)
                  DropdownMenuItem(value: v.id, child: Text('${v.plateNo} (max ${qty(v.maxWeightKg)} kg)')),
              ],
              onChanged: p.setVehicle,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: p.warehouseId,
              decoration: const InputDecoration(labelText: 'Warehouse · المستودع'),
              items: [for (final w in p.warehouses) DropdownMenuItem(value: w.id, child: Text(w.name))],
              onChanged: p.setWarehouse,
            ),
          ]),
          SectionCard(title: 'Totals · الإجماليات', children: [
            InfoRow('Customers', '${p.customerCount}'),
            InfoRow('Invoices', '${p.invoices.length}'),
            InfoRow('Total weight', '${qty(p.totalWeight)} kg',
                color: p.overCapacity ? Colors.red : null, bold: p.overCapacity),
            InfoRow('Total value', money(p.totalValue), bold: true),
            if (p.overCapacity)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('⚠ The load is heavier than this vehicle can carry.', style: TextStyle(color: Colors.red)),
              ),
          ]),
          SectionCard(title: 'Invoices', children: [
            for (final i in p.invoices) InfoRow('#${i.erpInvoiceNo} · ${i.customerName}', '${qty(i.totalWeightKg)} kg'),
          ]),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            icon: const Icon(Icons.check),
            label: const Text('Create trip'),
            onPressed: !p.canSubmit
                ? null
                : () async {
                    final ok = await p.submit();
                    if (!ok || !context.mounted) return;
                    showSnack(context, 'Trip ${p.created!.trip.tripNo} created.');
                    // Replace this page with the new trip; `true` tells the invoices page to refresh.
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (_) => TripDetailPage(tripId: p.created!.trip.id)),
                      result: true,
                    );
                  },
          ),
        ),
      ),
    );
  }
}
