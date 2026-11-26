import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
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
      appBar: AppBar(title: Text(s == null ? 'Settlement' : '${returnsOnly ? 'Returns' : 'Settlement'} · ${s.tripNo}')),
      body: AsyncBody(
        busy: p.busy,
        error: p.error,
        hasData: s != null,
        onRetry: p.load,
        child: s == null
            ? const SizedBox()
            : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                if (!returnsOnly)
                  SectionCard(title: 'Money · المبالغ', children: [
                    InfoRow('Loaded invoices', money(s.loadedValue)),
                    InfoRow('Returned goods', money(s.returnedValue)),
                    InfoRow('Delivered goods', money(s.deliveredValue)),
                    InfoRow('Credit sales (آجل)', money(s.creditSales)),
                    const Divider(),
                    InfoRow('Required to collect', money(s.requiredCollection), bold: true),
                    InfoRow('Collected', money(s.collectedAmount), bold: true),
                    InfoRow('Difference', money(s.difference),
                        bold: true, color: s.difference == 0 ? Colors.green : Colors.red),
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
