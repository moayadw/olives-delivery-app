import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../providers/office_providers.dart';
import '../widgets/common.dart';

/// Admin — DeliveryIntegrationLog: every request to / from the ERP (section 17).
/// Failed sends are retried by the server's background job; this screen is for checking them.
class ErpLogPage extends StatelessWidget {
  const ErpLogPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ErpLogProvider>();
    return Column(children: [
      SwitchListTile(
        title: const Text('Failed only'),
        value: p.failedOnly,
        onChanged: p.busy ? null : p.setFailedOnly,
      ),
      const Divider(height: 1),
      Expanded(
        child: AsyncBody(
          busy: p.busy,
          error: p.error,
          hasData: p.entries.isNotEmpty || !p.busy,
          onRetry: p.load,
          child: RefreshIndicator(
            onRefresh: p.load,
            child: p.entries.isEmpty
                ? ListView(children: const [
                    Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No ERP requests logged.'))),
                  ])
                : ListView.builder(
                    itemCount: p.entries.length,
                    itemBuilder: (_, i) {
                      final e = p.entries[i];
                      return ExpansionTile(
                        leading: Icon(e.success ? Icons.check_circle : Icons.error,
                            color: e.success ? Colors.green : Colors.red),
                        title: Text('${e.operation}${e.entityRef == null ? '' : ' · ${e.entityRef}'}'),
                        subtitle: Text('${e.direction} · attempt ${e.attemptNo} · ${dateTimeText(e.createdAt)}'),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InfoRow('Idempotency key', e.idempotencyKey),
                          if (e.error != null) _Block('Error', e.error!, Colors.red),
                          if (e.requestBody != null) _Block('Request', e.requestBody!),
                          if (e.responseBody != null) _Block('Response', e.responseBody!),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ),
    ]);
  }
}

class _Block extends StatelessWidget {
  const _Block(this.label, this.text, [this.color]);
  final String label;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
          const SizedBox(height: 2),
          SelectableText(text, style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: color)),
        ]),
      );
}
