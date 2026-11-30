import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../providers/auth_provider.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
import 'loading_page.dart';
import 'settlement_page.dart';

/// Section 07 — one trip: definition, totals, execution, stops in order.
class TripDetailPage extends StatelessWidget {
  const TripDetailPage({super.key, required this.tripId});
  final int tripId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => TripDetailProvider(c.read<TripRepository>(), tripId)..load(),
      child: const _TripDetailView(),
    );
  }
}

class _TripDetailView extends StatelessWidget {
  const _TripDetailView();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<TripDetailProvider>();
    final role = context.watch<AuthProvider>().user!.role;
    final d = p.detail;
    final t = d?.trip;

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const BrandHeader(),
        title: Text(t?.tripNo ?? 'Trip'),
        actions: [
          if (p.editable && role.canPlan)
            IconButton(
              tooltip: 'Cancel trip',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await confirmDialog(context, 'Cancel trip?', 'All invoices go back to Pending.')) return;
                if (await p.cancel() && context.mounted) Navigator.pop(context);
              },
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
                  if (d.warnings.isNotEmpty)
                    Card(
                      color: Colors.orange.shade50,
                      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(children: [for (final w in d.warnings) Text('⚠ $w')]),
                      ),
                    ),
                  SectionCard(
                    title: 'Trip definition · تعريف الرحلة',
                    trailing: TripStatusChip(t!.status),
                    children: [
                      InfoRow('Date', dateText(t.tripDate)),
                      InfoRow('Driver', t.driverName),
                      InfoRow('Vehicle', t.vehiclePlate),
                      InfoRow('Warehouse', t.warehouse),
                    ],
                  ),
                  SectionCard(title: 'Totals · الإجماليات', children: [
                    InfoRow('Customers', '${t.customerCount}'),
                    InfoRow('Invoices', '${t.invoiceCount}'),
                    InfoRow('Weight', '${qty(t.totalWeightKg)} kg'),
                    InfoRow('Value', money(t.totalValue), bold: true),
                  ]),
                  SectionCard(title: 'Execution · التنفيذ', children: [
                    InfoRow('Started', dateTimeText(t.startedAt)),
                    InfoRow('Ended', dateTimeText(t.endedAt)),
                  ]),
                  SectionCard(
                    title: 'Stops (visit order)',
                    children: [
                      for (var i = 0; i < d.stops.length; i++)
                        _StopTile(index: i, count: d.stops.length, canEdit: p.editable && role.canPlan),
                    ],
                  ),
                ]),
              ),
      ),
      bottomNavigationBar: t == null ? null : _Actions(status: t.status, role: role, tripId: t.id),
    );
  }
}

class _StopTile extends StatelessWidget {
  const _StopTile({required this.index, required this.count, required this.canEdit});
  final int index;
  final int count;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final p = context.read<TripDetailProvider>();
    final s = context.watch<TripDetailProvider>().detail!.stops[index];
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: CircleAvatar(child: Text('${s.sequence}')),
      title: Text(s.customer.name),
      subtitle: Text('${s.customer.address}${s.checkOutAt != null ? ' · visited' : ''}'),
      trailing: canEdit
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  icon: const Icon(Icons.arrow_upward), onPressed: index == 0 ? null : () => p.moveStop(index, -1)),
              IconButton(
                  icon: const Icon(Icons.arrow_downward),
                  onPressed: index == count - 1 ? null : () => p.moveStop(index, 1)),
            ])
          : null,
      children: [
        for (final inv in s.invoices)
          ListTile(
            dense: true,
            title: Text('#${inv.erpInvoiceNo} · ${money(inv.totalValue)} · ${inv.paymentType.labelAr}'),
            subtitle: Text(inv.lines.map((l) => '${l.itemName} × ${qty(l.qtyOrdered)}').join(', ')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              StatusChip(inv.deliveryStatus),
              if (canEdit)
                IconButton(
                  tooltip: 'Remove from trip',
                  icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                  onPressed: () => p.removeInvoice(inv.invoiceId),
                ),
            ]),
          ),
      ],
    );
  }
}

/// Buttons depend on the trip status and on what the role may DO (core/enums.dart).
/// A role that can't act on a step gets no button for it — the manager gets none at all (read-only).
class _Actions extends StatelessWidget {
  const _Actions({required this.status, required this.role, required this.tripId});
  final TripStatus status;
  final UserRole role;
  final int tripId;

  @override
  Widget build(BuildContext context) {
    final buttons = <Widget>[];

    if (role.canLoad && [TripStatus.assigned, TripStatus.loading].contains(status)) {
      buttons.add(FilledButton.icon(
        icon: const Icon(Icons.inventory_2_outlined),
        label: const Text('Loading sheet'),
        onPressed: () => _open(context, LoadingPage(tripId: tripId, asDriver: false)),
      ));
    }
    final settles = role.canConfirmReturns || role.canConfirmMoney || role.canCloseTrip;
    if (settles && status == TripStatus.settling) {
      buttons.add(FilledButton.icon(
        icon: const Icon(Icons.balance),
        label: const Text('Settlement'),
        onPressed: () => _open(context, SettlementPage(tripId: tripId)),
      ));
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
            children: [for (final b in buttons) Expanded(child: Padding(padding: const EdgeInsets.all(4), child: b))]),
      ),
    );
  }

  Future<void> _open(BuildContext context, Widget page) async {
    final p = context.read<TripDetailProvider>();
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await p.load();
  }
}
