import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/enums.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import 'motion.dart';

/// Small rounded pill: coloured dot + label. Base of the status chips.
class Pill extends StatelessWidget {
  const Pill(this.label, this.color, {super.key, this.dot = true});
  final String label;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.medium,
      curve: Motion.curve,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withAlpha(28), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot) ...[
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
        ],
        Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// Dark-green gradient with soft circles behind every AppBar — same look as the sign-in header.
/// Use as `AppBar(flexibleSpace: const BrandHeader(), ...)`.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key});

  @override
  Widget build(BuildContext context) => const ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.headerGradient),
          child: DecorCircles(),
        ),
      );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final DeliveryStatus status;

  @override
  Widget build(BuildContext context) => Pill(status.labelAr, status.color);
}

class TripStatusChip extends StatelessWidget {
  const TripStatusChip(this.status, {super.key});
  final TripStatus status;

  static const _colors = {
    TripStatus.draft: Colors.grey,
    TripStatus.assigned: Colors.blueGrey,
    TripStatus.loading: AppColors.amber,
    TripStatus.loaded: Colors.deepOrange,
    TripStatus.inProgress: AppColors.info,
    TripStatus.settling: Colors.purple,
    TripStatus.closed: AppColors.success,
    TripStatus.cancelled: Colors.black54,
  };

  static const _labels = {
    TripStatus.draft: 'Draft',
    TripStatus.assigned: 'Assigned',
    TripStatus.loading: 'Loading',
    TripStatus.loaded: 'Loaded',
    TripStatus.inProgress: 'On the road',
    TripStatus.settling: 'Settling',
    TripStatus.closed: 'Closed',
    TripStatus.cancelled: 'Cancelled',
  };

  static Color colorOf(TripStatus s) => _colors[s]!;

  @override
  Widget build(BuildContext context) => Pill(_labels[status]!, _colors[status]!);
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
    // Cross-fade between loading → error → content; banners slide open/closed with AnimatedSize.
    final Widget body;
    if (!hasData && busy) {
      body = const Center(key: ValueKey('loading'), child: CircularProgressIndicator(strokeWidth: 3));
    } else if (!hasData && error != null) {
      body = EmptyState(
        key: const ValueKey('error'),
        icon: Icons.wifi_off_rounded,
        title: 'Something went wrong',
        message: error!,
        color: AppColors.danger,
        action: FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      );
    } else {
      body = Column(key: const ValueKey('content'), children: [
        AnimatedSize(
          duration: Motion.fast,
          child: busy ? const LinearProgressIndicator(minHeight: 2) : const SizedBox(width: double.infinity),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.curve,
          child: error != null ? ErrorBanner(error!) : const SizedBox(width: double.infinity),
        ),
        Expanded(child: child),
      ]);
    }
    return AnimatedSwitcher(duration: Motion.medium, switchInCurve: Motion.curve, child: body);
  }
}

/// Friendly empty / error screen: round icon, title, one helpful sentence, optional button.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action, this.color});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.olive;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          PopIn(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [c.withAlpha(40), c.withAlpha(12)]),
              ),
              child: Icon(icon, size: 44, color: c),
            ),
          ),
          const SizedBox(height: 18),
          FadeSlideIn(
            index: 2,
            child: Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            FadeSlideIn(
              index: 3,
              child: Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 20), FadeSlideIn(index: 4, child: action!)],
        ]),
      ),
    );
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key, this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 4)});
  final String message;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: margin,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.danger.withAlpha(18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.danger.withAlpha(60)),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w500))),
      ]),
    );
  }
}

/// A coloured note (warning / info) shown above content.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner(this.message, {super.key, this.icon = Icons.info_outline_rounded, this.color = AppColors.amber});
  final String message;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withAlpha(22), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(message, style: TextStyle(color: color.withAlpha(240), fontWeight: FontWeight.w600))),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(color: AppColors.muted))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              fontSize: bold ? 15 : 14,
              color: color ?? AppColors.ink,
            ),
          ),
        ),
      ]),
    );
  }
}

/// White rounded card with a title row (optional icon + trailing widget).
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.children, this.trailing, this.icon});
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (icon != null) ...[
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: AppColors.oliveSoft, borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, size: 18, color: AppColors.olive),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 10),
          ...children,
        ]),
      ),
    );
  }
}

/// KPI tile: icon in a tinted square, big value, small label.
class StatTile extends StatelessWidget {
  const StatTile(
      {super.key, required this.label, required this.value, required this.icon, this.color = AppColors.olive});
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  static const _valueStyle = TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink);

  @override
  Widget build(BuildContext context) {
    // Compact: icon left, value + label right — fits any grid cell or row without overflowing.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line.withAlpha(140)),
        boxShadow: [BoxShadow(color: AppColors.oliveDark.withAlpha(16), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(
              colors: [color.withAlpha(40), color.withAlpha(16)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Icon(icon, size: 22, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              // Whole numbers count up from 0; anything else (money, text) is shown as is.
              child: int.tryParse(value) != null
                  ? CountUp(value: int.parse(value).toDouble(), format: (v) => '${v.round()}', style: _valueStyle)
                  : Text(value, style: _valueStyle),
            ),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
      ]),
    );
  }
}

/// Icon + text pair used inside list cards (e.g. "🚚 10-12345").
class MetaItem extends StatelessWidget {
  const MetaItem(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 15, color: AppColors.muted),
      const SizedBox(width: 4),
      Text(text, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
    ]);
  }
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: error ? AppColors.danger : null),
  );
}

Future<bool> confirmDialog(BuildContext context, String title, String message) async {
  final r = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.black45,
    transitionDuration: Motion.medium,
    // Dialog pops in: fade + slight zoom.
    transitionBuilder: (_, a, __, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(c), child: child),
      );
    },
    pageBuilder: (ctx, _, __) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes, continue')),
      ],
    ),
  );
  return r ?? false;
}

/// App-bar avatar with the user's initials; opens a menu with name, role and Sign out.
class UserMenu extends StatelessWidget {
  const UserMenu({super.key, required this.name, required this.role, this.onSignOut});
  final String name;
  final String role;

  /// Optional: runs instead of the default sign-out (e.g. the driver confirms unsent deliveries first).
  final Future<void> Function()? onSignOut;

  String get _initials => name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Account',
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      color: Colors.white,
      onSelected: (_) async {
        if (onSignOut != null) {
          await onSignOut!();
        } else {
          await context.read<AuthProvider>().logout();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            const SizedBox(height: 2),
            Pill(role, AppColors.olive, dot: false),
          ]),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'logout',
          child: Row(children: [
            Icon(Icons.logout_rounded, size: 20, color: AppColors.danger),
            SizedBox(width: 10),
            Text('Sign out', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
          ]),
        ),
      ],
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(colors: [AppColors.olive, AppColors.oliveDark]),
          border: Border.all(color: Colors.white.withAlpha(200), width: 2),
          boxShadow: [BoxShadow(color: Colors.black.withAlpha(40), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Text(_initials, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// Green "new trip" banner (from NewItemsWatch). Slides open, pops in, closes with ✕.
class NewAlertBanner extends StatelessWidget {
  const NewAlertBanner({super.key, required this.message, required this.onClose});
  final String? message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.curve,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : PopIn(
              key: ValueKey(message),
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                decoration: BoxDecoration(
                  gradient: AppColors.headerGradient,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: AppColors.olive.withAlpha(70), blurRadius: 14, offset: const Offset(0, 5)),
                  ],
                ),
                child: Row(children: [
                  const Icon(Icons.notifications_active_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(message!,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, height: 1.3)),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ]),
              ),
            ),
    );
  }
}
