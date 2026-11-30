import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../../core/enums.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/office_providers.dart';
import '../../repositories/repositories.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'collections_page.dart';
import 'dashboard_page.dart';
import 'erp_log_page.dart';
import 'invoices_page.dart';
import 'live_map_page.dart';
import 'loading_page.dart';
import 'settlement_page.dart';
import 'trips_page.dart';

/// Back Office: one home per role, with only the screens for that job.
/// RoleRouter (main.dart) picks the shell. What each role may DO is in core/enums.dart
/// (canPlan, canLoad, canConfirmReturns, canConfirmMoney, canCloseTrip, canViewErpLog).
///
/// | Role       | Tabs                                          |
/// |------------|-----------------------------------------------|
/// | Dispatcher | Pending invoices · Trips · Live map           |
/// | Warehouse  | To load · Returns                             |
/// | Accountant | To settle · Collections                       |
/// | Manager    | Dashboard · Live map · Trips (read-only)      |
/// | Admin      | Pending invoices · Trips · Live map · ERP log |
Widget shellFor(UserRole role) => switch (role) {
      UserRole.dispatcher => const DispatcherShell(),
      UserRole.warehouse => const WarehouseShell(),
      UserRole.accountant => const AccountantShell(),
      UserRole.manager => const ManagerShell(),
      UserRole.admin => const AdminShell(),
      UserRole.driver => throw StateError('Drivers use DriverHomePage'),
    };

/// One bottom-navigation tab of a shell.
class ShellTab {
  const ShellTab(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final Widget page;
}

// ---------------------------------------------------------------- Dispatcher
class DispatcherShell extends StatelessWidget {
  const DispatcherShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        providers: [
          ChangeNotifierProvider(create: (c) => InvoicesProvider(c.read<InvoiceRepository>())..load()),
          ChangeNotifierProvider(create: (c) => TripsProvider(c.read<TripRepository>())..load()),
          ChangeNotifierProvider(create: (c) => LiveProvider(c.read<DashboardRepository>())..load()),
        ],
        tabs: const [
          ShellTab('Pending invoices', Icons.receipt_long_outlined, InvoicesPage()),
          ShellTab('Trips', Icons.local_shipping_outlined, TripsPage()),
          ShellTab('Live map', Icons.map_outlined, LiveMapPage()),
        ],
      );
}

// ---------------------------------------------------------------- Admin = dispatcher + ERP log
class AdminShell extends StatelessWidget {
  const AdminShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        providers: [
          ChangeNotifierProvider(create: (c) => InvoicesProvider(c.read<InvoiceRepository>())..load()),
          ChangeNotifierProvider(create: (c) => TripsProvider(c.read<TripRepository>())..load()),
          ChangeNotifierProvider(create: (c) => LiveProvider(c.read<DashboardRepository>())..load()),
          ChangeNotifierProvider(create: (c) => ErpLogProvider(c.read<IntegrationRepository>())..load()),
        ],
        tabs: const [
          ShellTab('Pending invoices', Icons.receipt_long_outlined, InvoicesPage()),
          ShellTab('Trips', Icons.local_shipping_outlined, TripsPage()),
          ShellTab('Live map', Icons.map_outlined, LiveMapPage()),
          ShellTab('ERP log', Icons.sync_alt, ErpLogPage()),
        ],
      );
}

// ---------------------------------------------------------------- Warehouse
class WarehouseShell extends StatelessWidget {
  const WarehouseShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        tabs: [
          ShellTab(
            'To load',
            Icons.inventory_2_outlined,
            TripQueueTab(
              statuses: const {TripStatus.assigned, TripStatus.loading},
              emptyText: 'No trips waiting to be loaded.',
              pageFor: (t) => LoadingPage(tripId: t.id, asDriver: false),
              alertFor: (f) => f.length == 1
                  ? 'New trip ${f.first.tripNo} to load — driver ${f.first.driverName}.'
                  : '${f.length} new trips to load.',
            ),
          ),
          ShellTab(
            'Returns',
            Icons.assignment_return_outlined,
            TripQueueTab(
              statuses: const {TripStatus.settling},
              emptyText: 'No trips waiting for returns.',
              pageFor: (t) => SettlementPage(tripId: t.id, returnsOnly: true),
            ),
          ),
        ],
      );
}

// ---------------------------------------------------------------- Accountant
class AccountantShell extends StatelessWidget {
  const AccountantShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        providers: [
          ChangeNotifierProvider(
              create: (c) => CollectionsProvider(c.read<TripRepository>(), c.read<SettlementRepository>())..load()),
        ],
        tabs: [
          ShellTab(
            'To settle',
            Icons.balance,
            TripQueueTab(
              statuses: const {TripStatus.settling},
              emptyText: 'No trips waiting for settlement.',
              pageFor: (t) => SettlementPage(tripId: t.id),
              alertFor: (f) => f.length == 1
                  ? 'Trip ${f.first.tripNo} ended — ready to settle with ${f.first.driverName}.'
                  : '${f.length} trips ready to settle.',
            ),
          ),
          const ShellTab('Collections', Icons.payments_outlined, CollectionsPage()),
        ],
      );
}

// ---------------------------------------------------------------- Manager (read-only)
class ManagerShell extends StatelessWidget {
  const ManagerShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        providers: [
          ChangeNotifierProvider(create: (c) => DashboardProvider(c.read<DashboardRepository>())..load()),
          ChangeNotifierProvider(create: (c) => LiveProvider(c.read<DashboardRepository>())..load()),
          ChangeNotifierProvider(create: (c) => TripsProvider(c.read<TripRepository>())..load()),
        ],
        // Trip detail shows no action buttons for the manager (all can* permissions are false).
        tabs: const [
          ShellTab('Dashboard', Icons.dashboard_outlined, DashboardPage()),
          ShellTab('Live map', Icons.map_outlined, LiveMapPage()),
          ShellTab('Trips', Icons.local_shipping_outlined, TripsPage()),
        ],
      );
}

// ---------------------------------------------------------------- shared scaffold
/// App bar (tab title, user, sign out) + bottom navigation. Tabs stay alive in an IndexedStack.
class RoleShell extends StatelessWidget {
  const RoleShell({super.key, required this.tabs, this.providers = const []});
  final List<ShellTab> tabs;
  final List<SingleChildWidget> providers;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => OfficeNavProvider()), ...providers],
      child: _RoleScaffold(tabs: tabs),
    );
  }
}

/// Selected tab shows a filled icon with a small bounce.
Widget _filled(IconData icon) => PopIn(child: Icon(icon, color: AppColors.olive));

class _RoleScaffold extends StatelessWidget {
  const _RoleScaffold({required this.tabs});
  final List<ShellTab> tabs;

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<OfficeNavProvider>();
    final user = context.watch<AuthProvider>().user!;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const BrandHeader(),
        // Title slides/fades when the tab changes.
        title: AnimatedSwitcher(
          duration: Motion.medium,
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a), child: c),
          ),
          child: Text(tabs[nav.index].label, key: ValueKey(nav.index)),
        ),
        actions: [UserMenu(name: user.fullName, role: user.role.api), const SizedBox(width: 8)],
      ),
      // IndexedStack keeps every tab alive (scroll position, filters). Hidden tabs sit at opacity 0
      // and slightly lower, so the tab you pick fades and rises into place.
      body: IndexedStack(index: nav.index, children: [
        for (var i = 0; i < tabs.length; i++)
          AnimatedOpacity(
            opacity: i == nav.index ? 1 : 0,
            duration: Motion.medium,
            curve: Motion.curve,
            child: AnimatedSlide(
              offset: i == nav.index ? Offset.zero : const Offset(0, 0.02),
              duration: Motion.medium,
              curve: Motion.curve,
              child: tabs[i].page,
            ),
          ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: nav.index,
        onDestinationSelected: nav.select,
        animationDuration: Motion.medium,
        destinations: [
          for (final t in tabs)
            NavigationDestination(icon: Icon(t.icon), selectedIcon: _filled(t.icon), label: t.label),
        ],
      ),
    );
  }
}
