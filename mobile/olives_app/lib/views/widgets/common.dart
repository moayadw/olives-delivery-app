import 'package:flutter/material.dart';

import '../../core/enums.dart';

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final DeliveryStatus status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: status.color.withAlpha(30),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: status.color.withAlpha(128)),
      ),
      child: Text(status.labelAr, style: TextStyle(color: status.color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class TripStatusChip extends StatelessWidget {
  const TripStatusChip(this.status, {super.key});
  final TripStatus status;

  static const _colors = {
    TripStatus.draft: Colors.grey,
    TripStatus.assigned: Colors.blueGrey,
    TripStatus.loading: Colors.amber,
    TripStatus.loaded: Colors.orange,
    TripStatus.inProgress: Colors.blue,
    TripStatus.settling: Colors.purple,
    TripStatus.closed: Colors.green,
    TripStatus.cancelled: Colors.black54,
  };

  @override
  Widget build(BuildContext context) {
    final c = _colors[status]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withAlpha(30), borderRadius: BorderRadius.circular(20)),
      child: Text(status.api, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// Shows a spinner on first load, an error with Retry, or the content.
class AsyncBody extends StatelessWidget {
  const AsyncBody({
    super.key,
    required this.busy,
    required this.error,
    required this.hasData,
    required this.onRetry,
    required this.child,
  });

  final bool busy;
  final String? error;
  final bool hasData;
  final VoidCallback onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!hasData && busy) return const Center(child: CircularProgressIndicator());
    if (!hasData && error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.red),
            const SizedBox(height: 8),
            Text(error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ]),
        ),
      );
    }
    return Column(children: [
      if (busy) const LinearProgressIndicator(minHeight: 2),
      if (error != null) ErrorBanner(error!),
      Expanded(child: child),
    ]);
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.red.shade50,
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        const Icon(Icons.warning_amber, color: Colors.red),
        const SizedBox(width: 8),
        Expanded(child: Text(message, style: const TextStyle(color: Colors.red))),
      ]),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.bold = false, this.color});
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(label, style: TextStyle(color: Colors.grey.shade700))),
        Text(value, style: style),
      ]),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.children, this.trailing});
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 8),
          ...children,
        ]),
      ),
    );
  }
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: error ? Colors.red : null),
  );
}

Future<bool> confirmDialog(BuildContext context, String title, String message) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes')),
      ],
    ),
  );
  return r ?? false;
}
