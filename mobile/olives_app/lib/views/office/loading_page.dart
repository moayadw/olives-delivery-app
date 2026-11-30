import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/driver_providers.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';

/// Section 08 — combined loading sheet. Used by the warehouse (Back Office) and the driver.
/// Both must confirm; barcode scanning is optional.
class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key, required this.tripId, required this.asDriver});
  final int tripId;
  final bool asDriver;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => LoadingProvider(
        c.read<LoadingRepository>(),
        tripId,
        asDriver: asDriver,
        canLoad: asDriver || (c.read<AuthProvider>().user?.role.canLoad ?? false),
      )..load(),
      child: const _LoadingView(),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    final p = context.watch<LoadingProvider>();
    final s = p.sheet;
    final myConfirmation = p.asDriver ? s?.driverConfirmedAt : s?.warehouseConfirmedAt;
    // Show count / scan / confirm only to roles the API allows, and only until they've confirmed.
    final canAct = p.canLoad && myConfirmation == null;

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const BrandHeader(),
        title: Text(s == null ? 'Loading sheet' : 'Loading · ${s.tripNo}'),
        actions: [
          if (s != null && canAct)
            IconButton(
              tooltip: 'Scan barcodes',
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ChangeNotifierProvider.value(value: p, child: const ScanPage())),
              ),
            ),
        ],
      ),
      body: p.notStarted
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Preparing has not started yet.'),
                const SizedBox(height: 12),
                if (!p.asDriver && p.canLoad)
                  FilledButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Start preparing'),
                    onPressed: p.busy ? null : p.start,
                  )
                else
                  const Text('Wait for the warehouse to start.'),
              ]),
            )
          : AsyncBody(
              busy: p.busy,
              error: p.error,
              hasData: s != null,
              onRetry: p.load,
              child: s == null
                  ? const SizedBox()
                  : ListView(padding: const EdgeInsets.only(bottom: 100), children: [
                      if (!p.canLoad)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: Text(
                              'View only — the warehouse counts and confirms the load, then the driver confirms.',
                              style: TextStyle(color: Colors.grey)),
                        ),
                      SectionCard(
                          title: 'Invoices on this trip', children: [Text(s.invoiceNos.map((n) => '#$n').join('  '))]),
                      SectionCard(
                        title: p.asDriver ? 'Check the load' : 'Items to load',
                        trailing: SwapIn(
                          child: Text(
                            p.asDriver
                                ? '${p.checkedCount} / ${s.lines.length} checked'
                                : '${qty(s.totalLoaded)} / ${qty(s.totalRequired)}',
                            key: ValueKey(p.asDriver ? p.checkedCount : s.totalLoaded),
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.olive),
                          ),
                        ),
                        children: [
                          // Overall progress fills as items are ticked / loaded.
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: AnimatedBar(
                              value: p.asDriver
                                  ? (s.lines.isEmpty ? 0 : p.checkedCount / s.lines.length)
                                  : (s.totalRequired == 0 ? 0 : s.totalLoaded / s.totalRequired).toDouble(),
                              color: AppColors.success,
                              background: AppColors.line,
                              height: 6,
                            ),
                          ),
                          for (final (i, l) in s.lines.indexed)
                            FadeSlideIn(
                              key: ValueKey(l.itemId),
                              index: i,
                              child: AnimatedContainer(
                                duration: Motion.medium,
                                curve: Motion.curve,
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                decoration: BoxDecoration(
                                  color: p.isChecked(l) ? AppColors.success.withAlpha(20) : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  // Tick pops in when an item is checked (tap or scan).
                                  leading: SwapIn(
                                    child: Icon(
                                      p.isChecked(l) ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
                                      key: ValueKey(p.isChecked(l)),
                                      size: 28,
                                      color: p.isChecked(l) ? AppColors.success : Colors.grey,
                                    ),
                                  ),
                                  title: Text(l.itemName),
                                  subtitle: Text('${l.unit}${l.barcode == null ? '' : ' · ${l.barcode}'}'),
                                  // Driver sees what the warehouse loaded vs required.
                                  trailing: Text('${qty(l.qtyLoaded)} / ${qty(l.qtyRequired)}',
                                      style: const TextStyle(fontWeight: FontWeight.bold)),
                                  // Tap without scanning: warehouse marks it fully loaded; driver ticks it as counted.
                                  onTap: !canAct
                                      ? null
                                      : p.asDriver
                                          ? () => p.toggleCheck(l.itemId)
                                          : () => p.setQty(l.itemId, l.qtyRequired),
                                ),
                              ),
                            ),
                          if (canAct)
                            Text(
                              p.asDriver
                                  ? 'Count each item and tap it, or scan its barcode (top right).'
                                  : 'Tip: tap an item to mark it fully loaded, or scan each carton.',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                        ],
                      ),
                      SectionCard(title: 'Confirmations', children: [
                        InfoRow('Warehouse', dateTimeText(s.warehouseConfirmedAt)),
                        InfoRow('Driver', dateTimeText(s.driverConfirmedAt)),
                      ]),
                    ]),
            ),
      bottomNavigationBar: s == null || !canAct
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (p.waitingForWarehouse)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Waiting for the warehouse to finish loading (${qty(s.totalLoaded)} / ${qty(s.totalRequired)}).',
                        style: const TextStyle(color: Colors.orange),
                      ),
                    ),
                  FilledButton.icon(
                    icon: const Icon(Icons.verified),
                    label: Text(p.asDriver ? 'Confirm: I received this load' : 'Confirm loading'),
                    onPressed: !p.canConfirm || p.busy ? null : p.confirm,
                  ),
                ]),
              ),
            ),
    );
  }
}

/// Barcode verification with the phone camera.
class ScanPage extends StatelessWidget {
  const ScanPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(create: (_) => ScannerProvider(), child: const _ScanView());
  }
}

class _ScanView extends StatelessWidget {
  const _ScanView();

  @override
  Widget build(BuildContext context) {
    final loading = context.watch<LoadingProvider>();
    final scanner = context.read<ScannerProvider>();
    final s = loading.sheet;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const BrandHeader(),
        title: Text(s == null
            ? 'Scan'
            : loading.asDriver
                ? 'Scan · ${loading.checkedCount} / ${s.lines.length} checked'
                : 'Scan · ${qty(s.totalLoaded)} / ${qty(s.totalRequired)}'),
      ),
      body: Column(children: [
        Expanded(
          flex: 3,
          child: MobileScanner(
            onDetect: (capture) {
              final code = capture.barcodes.firstOrNull?.rawValue;
              if (code != null && scanner.accept(code)) loading.scan(code);
            },
          ),
        ),
        if (loading.error != null) ErrorBanner(loading.error!),
        Expanded(
          flex: 2,
          child: ListView(children: [
            for (final l in s?.lines ?? const <LoadingLine>[])
              ListTile(
                dense: true,
                leading: Icon(loading.isChecked(l) ? Icons.check_circle : Icons.circle_outlined,
                    color: loading.isChecked(l) ? Colors.green : Colors.grey),
                title: Text(l.itemName),
                trailing: Text('${qty(l.qtyLoaded)} / ${qty(l.qtyRequired)}'),
              ),
          ]),
        ),
      ]),
    );
  }
}
