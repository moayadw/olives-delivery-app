import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'create_trip_page.dart';

/// Sections 05 & 06 — invoices from the ERP, and manual assignment (select → create trip).
class InvoicesPage extends StatelessWidget {
  const InvoicesPage({super.key});

  /// Pending first: it's the dispatcher's main queue.
  static const _filters = <DeliveryStatus?>[
    DeliveryStatus.pending,
    null,
    DeliveryStatus.rescheduled,
    DeliveryStatus.assigned,
    DeliveryStatus.preparing,
    DeliveryStatus.loaded,
    DeliveryStatus.outForDelivery,
    DeliveryStatus.delivered,
    DeliveryStatus.partiallyDelivered,
    DeliveryStatus.failedDelivery,
    DeliveryStatus.returned,
    DeliveryStatus.cancelled,
  ];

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
        // Search + import
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: p.searchController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search invoice no. or customer',
                  prefixIcon: const Icon(Icons.search_rounded),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.line)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.line)),
                ),
                onSubmitted: (_) => p.load(),
              ),
            ),
            if (canPlan) ...[
              const SizedBox(width: 10),
              Tooltip(
                message: 'Import from ERP',
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(52, 52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: p.busy ? null : p.importFromErp,
                    child: const Icon(Icons.cloud_download_rounded),
                  ),
                ),
              ),
            ],
          ]),
        ),
        // Status filters
        SizedBox(
          height: 58,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            children: [
              for (final s in _filters)
                _StatusFilter(status: s, selected: p.statusFilter == s, onTap: () => p.setFilter(s)),
            ],
          ),
        ),
        // Count line
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
          child: Row(children: [
            Text('${p.invoices.length} invoice${p.invoices.length == 1 ? '' : 's'}',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            const Spacer(),
            if (canPlan && p.invoices.any(p.canSelect))
              const Text('Tap invoices to plan a trip', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        Expanded(
          child: AsyncBody(
            busy: p.busy,
            error: p.error,
            hasData: p.invoices.isNotEmpty || !p.busy,
            onRetry: p.load,
            child: RefreshIndicator(
              onRefresh: p.load,
              child: p.invoices.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 40),
                      _EmptyInvoices(canPlan: canPlan),
                    ])
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 2, bottom: 16),
                      itemCount: p.invoices.length,
                      itemBuilder: (_, i) {
                        final inv = p.invoices[i];
                        return FadeSlideIn(
                          key: ValueKey(inv.id),
                          index: i,
                          child: _InvoiceCard(
                            invoice: inv,
                            selectable: canPlan && p.canSelect(inv),
                            selected: p.selected.contains(inv.id),
                            onTap: () => p.toggle(inv.id),
                            // Partially delivered + trip closed -> send the missing / damaged items again.
                            onRedeliver: canPlan &&
                                    inv.deliveryStatus == DeliveryStatus.partiallyDelivered &&
                                    inv.activeTripNo == null
                                ? () => _openRedelivery(context, inv)
                                : null,
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ]),
      // Slides up when the first invoice is selected.
      bottomNavigationBar: AnimatedSize(
        duration: Motion.medium,
        curve: Motion.curve,
        child: p.selected.isEmpty ? const SizedBox(width: double.infinity) : const _CreateTripBar(),
      ),
    );
  }
}

/// Filter pill: white with a coloured dot; olive with white text when selected.
class _StatusFilter extends StatelessWidget {
  const _StatusFilter({required this.status, required this.selected, required this.onTap});
  final DeliveryStatus? status;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dot = status?.color ?? AppColors.olive;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.curve,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.olive : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: selected ? AppColors.olive : AppColors.line),
              boxShadow: selected
                  ? [BoxShadow(color: AppColors.olive.withAlpha(60), blurRadius: 8, offset: const Offset(0, 3))]
                  : const [],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (status != null) ...[
                AnimatedContainer(
                  duration: Motion.fast,
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: selected ? Colors.white : dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
              ],
              Text(
                status?.label ?? 'All',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : AppColors.ink,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One invoice: number + amount, customer, details, status. Olive outline + tick when selected.
class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({
    required this.invoice,
    required this.selectable,
    required this.selected,
    required this.onTap,
    this.onRedeliver,
  });
  final InvoiceSummary invoice;
  final bool selectable;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onRedeliver;

  @override
  Widget build(BuildContext context) {
    final inv = invoice;
    final due = inv.requiredDeliveryDate;
    final overdue = due != null && due.isBefore(DateUtils.dateOnly(DateTime.now())) && selectable;

    return AnimatedContainer(
      duration: Motion.fast,
      curve: Motion.curve,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFF3F8F5) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border:
            Border.all(color: selected ? AppColors.olive : AppColors.line.withAlpha(140), width: selected ? 1.6 : 1),
        boxShadow: [
          BoxShadow(
              color: AppColors.oliveDark.withAlpha(selected ? 30 : 14), blurRadius: 12, offset: const Offset(0, 4))
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: selectable ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Leading(status: inv.deliveryStatus, selectable: selectable, selected: selected),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text('#${inv.erpInvoiceNo}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.muted)),
                    ),
                    Text(money(inv.totalValue), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 2),
                  Text(inv.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 14, runSpacing: 4, children: [
                    MetaItem(Icons.place_outlined, inv.zone ?? 'No zone'),
                    MetaItem(Icons.scale_outlined, '${qty(inv.totalWeightKg)} kg'),
                    MetaItem(Icons.payments_outlined, inv.paymentType.labelAr),
                  ]),
                  if (inv.activeTripNo != null) ...[
                    // e.g. a rescheduled invoice: it can be planned again only after its trip is closed.
                    const SizedBox(height: 6),
                    Row(children: [
                      const Icon(Icons.local_shipping_outlined, size: 15, color: AppColors.info),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          switch (inv.deliveryStatus) {
                            DeliveryStatus.rescheduled => 'On ${inv.activeTripNo} · free after that trip is closed',
                            DeliveryStatus.partiallyDelivered =>
                              'On ${inv.activeTripNo} · missing items can be sent after it is closed',
                            _ => 'On ${inv.activeTripNo}',
                          },
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.info),
                        ),
                      ),
                    ]),
                  ],
                  const SizedBox(height: 10),
                  Row(children: [
                    StatusChip(inv.deliveryStatus),
                    const SizedBox(width: 6),
                    Pill('P${inv.priority}', AppColors.muted, dot: false),
                    const Spacer(),
                    Icon(Icons.event_outlined, size: 15, color: overdue ? AppColors.danger : AppColors.muted),
                    const SizedBox(width: 4),
                    Text(
                      overdue ? 'Overdue · ${dateText(due)}' : 'Due ${dateText(due)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: overdue ? FontWeight.w700 : FontWeight.w500,
                        color: overdue ? AppColors.danger : AppColors.muted,
                      ),
                    ),
                  ]),
                  if (onRedeliver != null) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: onRedeliver,
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('Send missing items'),
                      ),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Opens the "Send missing items" sheet; on success the invoice is in Rescheduled, ready to plan.
Future<void> _openRedelivery(BuildContext context, InvoiceSummary inv) async {
  final invoices = context.read<InvoicesProvider>();
  final repo = context.read<InvoiceRepository>();
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => ChangeNotifierProvider(
      create: (_) => RedeliveryProvider(repo, inv)..load(),
      child: const _RedeliverySheet(),
    ),
  );
  if (sent == true) {
    invoices.message = '#${inv.erpInvoiceNo} is back in planning — select it under Rescheduled to create a trip.';
    invoices.setFilter(DeliveryStatus.rescheduled);
  }
}

class _RedeliverySheet extends StatelessWidget {
  const _RedeliverySheet();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<RedeliveryProvider>();
    final inv = p.invoice;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Send missing items', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('#${inv.erpInvoiceNo} · ${inv.customerName}\n'
              'Choose what to deliver again (e.g. replacements for damaged or expired goods). '
              'Anything left at 0 stays returned.',
              style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 12),
          if (p.busy && p.lines.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (p.lines.isEmpty)
            const Text('Nothing was returned on this invoice.')
          else
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final (i, l) in p.lines.indexed) FadeSlideIn(index: i, child: _RedeliveryLine(line: l)),
              ]),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: p.noteController,
            decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. replace the damaged boxes'),
          ),
          if (p.error != null) ErrorBanner(p.error!, margin: const EdgeInsets.only(top: 10)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwapIn(
                  child: Text('${qty(p.totalQty)} to send · ${money(p.value)}',
                      key: ValueKey(p.totalQty), style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                Text(inv.paymentType == PaymentMethod.credit ? "Added to the customer's credit" : 'Collected on delivery',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            FilledButton.icon(
              onPressed: p.busy || p.totalQty == 0
                  ? null
                  : () async {
                      if (await p.submit() && context.mounted) Navigator.pop(context, true);
                    },
              icon: const Icon(Icons.replay_rounded),
              label: const Text('Send again'),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// One returned item with a - / + stepper (0 ... returned quantity).
class _RedeliveryLine extends StatelessWidget {
  const _RedeliveryLine({required this.line});
  final InvoiceLine line;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<RedeliveryProvider>();
    final n = p.qty[line.id] ?? 0;
    return AnimatedContainer(
      duration: Motion.fast,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: n > 0 ? AppColors.oliveSoft : AppColors.sand,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(line.itemName, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${qty(line.qtyReturned)} ${line.unit} returned · ${qty(line.qtyDelivered)} delivered',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        IconButton(
          onPressed: n > 0 ? () => p.change(line, -1) : null,
          icon: const Icon(Icons.remove_circle_outline_rounded),
        ),
        SizedBox(
          width: 34,
          child: SwapIn(
            child: Text(qty(n),
                key: ValueKey(n),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
        IconButton(
          onPressed: n < line.qtyReturned ? () => p.change(line, 1) : null,
          icon: const Icon(Icons.add_circle_outline_rounded, color: AppColors.olive),
        ),
      ]),
    );
  }
}

/// Round select box for plannable invoices; a status-coloured receipt icon for the rest.
class _Leading extends StatelessWidget {
  const _Leading({required this.status, required this.selectable, required this.selected});
  final DeliveryStatus status;
  final bool selectable;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    if (!selectable) {
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: status.color.withAlpha(26), borderRadius: BorderRadius.circular(11)),
        child: Icon(Icons.receipt_long_rounded, size: 19, color: status.color),
      );
    }
    return AnimatedContainer(
      duration: Motion.fast,
      curve: Motion.curve,
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: selected ? AppColors.olive : Colors.white,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: selected ? AppColors.olive : AppColors.line, width: 1.6),
      ),
      child: SwapIn(
        child: selected
            ? const Icon(Icons.check_rounded, key: ValueKey('on'), size: 20, color: Colors.white)
            : const SizedBox(key: ValueKey('off')),
      ),
    );
  }
}

class _EmptyInvoices extends StatelessWidget {
  const _EmptyInvoices({required this.canPlan});
  final bool canPlan;

  @override
  Widget build(BuildContext context) {
    final p = context.read<InvoicesProvider>();
    final pendingView = p.statusFilter == DeliveryStatus.pending && p.searchController.text.trim().isEmpty;
    if (!pendingView) {
      return const EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No invoices match',
        message: 'Try another status or search.',
      );
    }
    return EmptyState(
      icon: Icons.inbox_rounded,
      title: 'All caught up',
      message: 'No invoices waiting to be planned.\nImport the latest ones from the ERP.',
      action: canPlan
          ? FilledButton.icon(
              onPressed: p.busy ? null : p.importFromErp,
              icon: const Icon(Icons.cloud_download_rounded),
              label: const Text('Import from ERP'),
            )
          : null,
    );
  }
}

/// Bottom panel while invoices are selected: totals + "Create trip".
class _CreateTripBar extends StatelessWidget {
  const _CreateTripBar();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<InvoicesProvider>();
    final n = p.selected.length;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: AppColors.oliveDark.withAlpha(40), blurRadius: 20, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
          child: Row(children: [
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                SwapIn(
                  child: Text('$n invoice${n == 1 ? '' : 's'} selected',
                      key: ValueKey(n), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 2),
                Text('${qty(p.selectedWeight)} kg · ${money(p.selectedValue)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            IconButton(
              tooltip: 'Clear selection',
              onPressed: p.clearSelection,
              icon: const Icon(Icons.close_rounded, color: AppColors.muted),
            ),
            const SizedBox(width: 4),
            FilledButton.icon(
              icon: const Icon(Icons.add_road_rounded),
              label: const Text('Create trip'),
              onPressed: () async {
                final created = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => CreateTripPage(invoices: p.selectedInvoices)),
                );
                if (created == true) {
                  p.clearSelection();
                  await p.load();
                  // Refresh the shell's Trips tab, if this shell has one.
                  if (context.mounted) await context.read<TripsProvider?>()?.load();
                }
              },
            ),
          ]),
        ),
      ),
    );
  }
}
