import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';

/// Section 14 — trip settlement. Warehouse confirms returns, accountant confirms money, then close.
/// [returnsOnly]: the warehouse's Returns tab — shows only the returned-goods part.
/// Buttons follow the role's permissions (see `UserRole.canConfirmReturns` etc. in core/enums.dart).
class SettlementPage extends StatelessWidget {
  const SettlementPage({super.key, required this.tripId, this.returnsOnly = false});
  final int tripId;
  final bool returnsOnly;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => SettlementProvider(c.read<SettlementRepository>(), tripId)..load(),
      child: _SettlementView(returnsOnly: returnsOnly),
    );
  }
}

class _SettlementView extends StatelessWidget {
  const _SettlementView({required this.returnsOnly});
  final bool returnsOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.watch<SettlementProvider>();
    final role = context.watch<AuthProvider>().user!.role;
    final s = p.data;

    return Scaffold(
      appBar: AppBar(flexibleSpace: const BrandHeader(), title: Text(s == null ? 'Settlement' : '${returnsOnly ? 'Returns' : 'Settlement'} · ${s.tripNo}')),
      body: AsyncBody(
        busy: p.busy,
        error: p.error,
        hasData: s != null,
        onRetry: p.load,
        child: s == null
            ? const SizedBox()
            : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                if (!returnsOnly)
                  // The §14 calculation, read top to bottom like a receipt.
                  SectionCard(title: 'Money · المبالغ', icon: Icons.receipt_long_outlined, children: [
                    _ReceiptLine('Loaded invoices', money(s.loadedValue)),
                    _ReceiptLine('Returned goods', money(s.returnedValue), sign: '−'),
                    _ReceiptLine('Delivered goods', money(s.deliveredValue), sign: '=', strong: true),
                    _ReceiptLine('Credit sales (آجل)', money(s.creditSales), sign: '−'),
                    _ReceiptLine('Required to collect', money(s.requiredCollection), sign: '=', strong: true),
                    _ReceiptLine('Collected by driver', money(s.collectedAmount)),
                    const SizedBox(height: 10),
                    _DifferenceBadge(s.difference),
                  ]),
                SectionCard(
                  title: 'Returned goods · المرتجعات',
                  trailing: Text(
                      s.warehouseConfirmedAt == null ? 'Not confirmed' : '✓ ${dateTimeText(s.warehouseConfirmedAt)}'),
                  children: [
                    if (s.returns.isEmpty) const Text('Nothing to return.'),
                    for (final r in s.returns)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(children: [
                          Expanded(child: Text('${r.itemName}\nexpected back: ${qty(r.qtyExpectedBack)}')),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: p.receivedControllers[r.itemId],
                              enabled: role.canConfirmReturns && s.warehouseConfirmedAt == null,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(isDense: true, labelText: 'Received'),
                            ),
                          ),
                        ]),
                      ),
                    if (role.canConfirmReturns && s.warehouseConfirmedAt == null)
                      FilledButton(
                          onPressed: p.busy ? null : p.confirmReturns, child: const Text('Confirm returns received')),
                  ],
                ),
                if (!returnsOnly)
                  SectionCard(
                    title: 'Accountant',
                    trailing: Text(s.accountantConfirmedAt == null
                        ? 'Not confirmed'
                        : '✓ ${dateTimeText(s.accountantConfirmedAt)}'),
                    children: [
                      if (role.canConfirmMoney && s.accountantConfirmedAt == null)
                        FilledButton(
                          onPressed: p.busy ? null : p.confirmMoney,
                          child: Text('Confirm ${money(s.collectedAmount)} received'),
                        )
                      else
                        const Text('The accountant confirms the money handed in by the driver.'),
                    ],
                  ),
                if (!returnsOnly && s.blockers.isNotEmpty)
                  SectionCard(title: 'Before closing', children: [for (final b in s.blockers) Text('• $b')]),
                if (!returnsOnly && role.canCloseTrip)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      icon: const Icon(Icons.lock),
                      label: const Text('Close trip & send to ERP'),
                      onPressed: !s.canClose || p.busy
                          ? null
                          : () async {
                              if (!await confirmDialog(
                                  context, 'Close trip?', 'Results will be sent to the ERP. This can\'t be undone.')) {
                                return;
                              }
                              await p.close();
                              if (p.error == null && context.mounted) showSnack(context, 'Trip closed.');
                            },
                    ),
                  ),
              ]),
      ),
    );
  }
}

/// One line of the settlement receipt: optional − / = sign, label, amount.
class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine(this.label, this.value, {this.sign, this.strong = false});
  final String label;
  final String value;
  final String? sign;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
      fontSize: strong ? 15 : 14,
      color: AppColors.ink,
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: strong ? const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))) : null,
      child: Row(children: [
        SizedBox(
          width: 18,
          child: Text(sign ?? '', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
        ),
        Expanded(child: Text(label, style: strong ? style : const TextStyle(color: AppColors.muted))),
        Text(value, style: style),
      ]),
    );
  }
}

/// Big result of the settlement: green when the money matches, red with the gap otherwise.
class _DifferenceBadge extends StatelessWidget {
  const _DifferenceBadge(this.difference);
  final double difference;

  @override
  Widget build(BuildContext context) {
    final ok = difference == 0;
    final c = ok ? AppColors.success : AppColors.danger;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.withAlpha(22), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(ok ? Icons.verified_rounded : Icons.warning_amber_rounded, color: c, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Difference', style: TextStyle(color: c, fontWeight: FontWeight.w600)),
            Text(ok ? 'Money matches' : 'Money does not match yet',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        Text(money(difference), style: TextStyle(color: c, fontSize: 20, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}
