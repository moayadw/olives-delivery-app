import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:signature/signature.dart';

import '../../core/enums.dart';
import '../../core/formatters.dart';
import '../../models/models.dart';
import '../../providers/driver_providers.dart';
import '../../repositories/repositories.dart';
import '../../services/offline_queue.dart';
import '../widgets/common.dart';

/// Sections 11 & 12 — record the result of ONE invoice at the customer:
/// full / partial / not delivered / rescheduled, proof of delivery, and payment.
class DeliveryPage extends StatelessWidget {
  const DeliveryPage({super.key, required this.invoice, required this.customerName});
  final TripInvoice invoice;
  final String customerName;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (c) => DeliveryFormProvider(
        master: c.read<MasterDataRepository>(),
        queue: c.read<OfflineQueue>(),
        invoice: invoice,
      )..load(),
      child: _DeliveryView(customerName: customerName),
    );
  }
}

class _DeliveryView extends StatelessWidget {
  const _DeliveryView({required this.customerName});
  final String customerName;

  static const _results = [
    (DeliveryStatus.delivered, 'Delivered', Icons.check_circle),
    (DeliveryStatus.partiallyDelivered, 'Partial', Icons.incomplete_circle),
    (DeliveryStatus.failedDelivery, 'Not delivered', Icons.cancel),
    (DeliveryStatus.rescheduled, 'Reschedule', Icons.event_repeat),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DeliveryFormProvider>();
    final inv = p.invoice;

    return Scaffold(
      appBar: AppBar(flexibleSpace: const BrandHeader(), title: Text('#${inv.erpInvoiceNo} · $customerName')),
      body: ListView(padding: const EdgeInsets.only(bottom: 120), children: [
        if (p.error != null) ErrorBanner(p.error!),

        // 1) Result
        SectionCard(title: 'Result', children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in _results)
              ChoiceChip(
                avatar: Icon(r.$3, size: 18, color: r.$1.color),
                label: Text(r.$2),
                selected: p.result == r.$1,
                onSelected: (_) => p.setResult(r.$1),
              ),
          ]),
        ]),

        // 2) Quantities
        SectionCard(title: 'Items', children: [
          // Lines already settled on an earlier trip (nothing remaining) are hidden.
          for (final l in inv.lines.where((l) => l.qtyRemaining > 0))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: Text('${l.itemName}\n${qty(l.qtyRemaining)} ${l.unit} on invoice')),
                if (p.result == DeliveryStatus.partiallyDelivered)
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: p.deliveredControllers[l.id],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(isDense: true, labelText: 'Delivered'),
                      onChanged: (_) => p.safeNotify(),
                    ),
                  )
                else
                  Text(
                    p.somethingDelivered ? '✓ ${qty(l.qtyRemaining)}' : '↩ ${qty(l.qtyRemaining)}',
                    style: TextStyle(color: p.somethingDelivered ? Colors.green : Colors.red),
                  ),
              ]),
            ),
          if (p.result == DeliveryStatus.partiallyDelivered)
            const Text('The rest goes back to the warehouse as returned.', style: TextStyle(fontSize: 12)),
        ]),

        // 3) Reason / new date
        if (p.needsReason)
          SectionCard(title: 'Reason', children: [
            DropdownButtonFormField<int>(
              value: p.reasonId,
              decoration: const InputDecoration(labelText: 'Choose a reason'),
              items: [
                for (final r in p.reasonsForResult)
                  DropdownMenuItem(value: r.id, child: Text('${r.nameAr} · ${r.nameEn}')),
              ],
              onChanged: p.setReason,
            ),
            if (p.result == DeliveryStatus.rescheduled)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: const Text('New delivery date'),
                subtitle: Text(dateText(p.rescheduleTo)),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.now().add(const Duration(days: 1)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 60)),
                  );
                  if (d != null) p.setRescheduleDate(d);
                },
              ),
            const SizedBox(height: 8),
            TextField(controller: p.notesController, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),

        // 4) Proof of delivery (POD)
        if (p.needsProof)
          SectionCard(title: 'Proof of delivery · إثبات التسليم', children: [
            TextField(
              controller: p.receiverController,
              decoration: const InputDecoration(labelText: 'Received by (name)'),
            ),
            const SizedBox(height: 12),
            const Text('Customer signature'),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(border: Border.all(color: Colors.grey)),
              child: Signature(controller: p.signatureController, height: 160, backgroundColor: Colors.grey.shade100),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: p.signatureController.clear, child: const Text('Clear')),
            ),
            const Text('Photos (goods / stamped invoice)'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final path in p.photoPaths)
                Stack(children: [
                  Image.file(File(path), width: 80, height: 80, fit: BoxFit.cover),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: InkWell(
                      onTap: () => p.removePhoto(path),
                      child: const CircleAvatar(radius: 10, child: Icon(Icons.close, size: 12)),
                    ),
                  ),
                ]),
              OutlinedButton.icon(
                  onPressed: p.addPhoto, icon: const Icon(Icons.photo_camera), label: const Text('Add')),
            ]),
          ]),

        // 5) Payment
        if (p.somethingDelivered)
          SectionCard(title: 'Payment · التحصيل', children: [
            InfoRow('Delivered value', money(p.deliveredValue), bold: true),
            if (p.isCredit)
              const Text('Credit customer (آجل) — nothing to collect.', style: TextStyle(color: Colors.blueGrey))
            else ...[
              const SizedBox(height: 8),
              SegmentedButton<PaymentMethod>(
                segments: const [
                  ButtonSegment(value: PaymentMethod.cash, label: Text('Cash')),
                  ButtonSegment(value: PaymentMethod.cheque, label: Text('Cheque')),
                  ButtonSegment(value: PaymentMethod.transfer, label: Text('Transfer')),
                ],
                selected: {p.method},
                onSelectionChanged: (s) => p.setMethod(s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: p.amountController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount collected (JD)'),
              ),
              if (p.method == PaymentMethod.cheque) ...[
                const SizedBox(height: 12),
                TextField(
                    controller: p.chequeNoController, decoration: const InputDecoration(labelText: 'Cheque number')),
              ],
              if (p.method == PaymentMethod.transfer) ...[
                const SizedBox(height: 12),
                TextField(
                    controller: p.transferRefController,
                    decoration: const InputDecoration(labelText: 'Transfer reference')),
              ],
            ],
          ]),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            icon: p.busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save),
            label: const Text('Save'),
            onPressed: p.busy
                ? null
                : () async {
                    final ok = await p.submit();
                    if (!ok || !context.mounted) return;
                    showSnack(context, p.savedOffline ? 'Saved on the phone — will sync when online.' : 'Saved.');
                    Navigator.pop(context);
                  },
          ),
        ),
      ),
    );
  }
}
