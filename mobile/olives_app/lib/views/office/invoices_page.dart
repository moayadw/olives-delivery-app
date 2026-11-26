import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../providers/auth_provider.dart';
import '../../providers/office_providers.dart';
import '../widgets/common.dart';
import 'create_trip_page.dart';

/// Sections 05 & 06 — invoices from the ERP, and manual assignment (select → create trip).
class InvoicesPage extends StatelessWidget {
  const InvoicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<InvoicesProvider>();
    final canPlan = context.watch<AuthProvider>().user!.role.canPlan;

    if (p.message != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showSnack(context, p.message!);
        p.clearMessage();
      });
    }

    return Scaffold(
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: p.searchController,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Search invoice no. or customer',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (_) => p.load(),
              ),
            ),
            const SizedBox(width: 8),
            if (canPlan)
              FilledButton.tonalIcon(
                onPressed: p.busy ? null : p.importFromErp,
                icon: const Icon(Icons.cloud_download_outlined),
                label: const Text('Import from ERP'),
              ),
          ]),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              _FilterChip(label: 'All', selected: p.statusFilter == null, onTap: () => p.setFilter(null)),
              for (final s in DeliveryStatus.values)
                _FilterChip(label: s.labelAr, selected: p.statusFilter == s, onTap: () => p.setFilter(s)),
            ],
          ),
        ),
        Expanded(
          child: AsyncBody(
            busy: p.busy,
            error: p.error,
            hasData: p.invoices.isNotEmpty || !p.busy,
            onRetry: p.load,
            child: p.invoices.isEmpty
                ? const Center(child: Text('No invoices. Try "Import from ERP".'))
                : RefreshIndicator(
                    onRefresh: p.load,
                    child: ListView.separated(
                      itemCount: p.invoices.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final inv = p.invoices[i];
                        final selectable = canPlan && p.canSelect(inv);
                        return ListTile(
                          leading: selectable
                              ? Checkbox(value: p.selected.contains(inv.id), onChanged: (_) => p.toggle(inv.id))
                              : const SizedBox(width: 48),
                          title: Text('#${inv.erpInvoiceNo} · ${inv.customerName}'),
                          subtitle: Text(
                            '${inv.zone ?? '—'} · ${qty(inv.totalWeightKg)} kg · ${inv.paymentType.labelAr} · '
                            'Due ${dateText(inv.requiredDeliveryDate)} · P${inv.priority}',
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(money(inv.totalValue)),
                              const SizedBox(height: 4),
                              StatusChip(inv.deliveryStatus)
                            ],
                          ),
                          onTap: selectable ? () => p.toggle(inv.id) : null,
                        );
                      },
                    ),
                  ),
          ),
        ),
      ]),
      bottomNavigationBar: p.selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  icon: const Icon(Icons.add_road),
                  label: Text('Create trip · ${p.selected.length} invoice(s) · ${qty(p.selectedWeight)} kg'),
                  onPressed: () async {
                    final created = await Navigator.push<bool>(
                      context,
                      MaterialPageRoute(builder: (_) => CreateTripPage(invoices: p.selectedInvoices)),
                    );
                    if (created == true) {
                      p.selected.clear();
                      await p.load();
                      // Refresh the shell's Trips tab, if this shell has one.
                      if (context.mounted) await context.read<TripsProvider?>()?.load();
                    }
                  },
                ),
              ),
            ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(label: Text(label), selected: selected, onSelected: (_) => onTap()),
      );
}
