// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/api_client.dart';
import 'core/enums.dart';
import 'providers/auth_provider.dart';
import 'repositories/repositories.dart';
import 'services/location_service.dart';
import 'services/offline_queue.dart';
import 'views/auth/login_page.dart';
import 'views/driver/driver_home_page.dart';
import 'views/office/role_shells.dart';

void main() {
  final api = ApiClient();
  runApp(
    MultiProvider(
      providers: [
        // Data layer (plain objects)
        Provider.value(value: api),
        Provider(create: (_) => AuthRepository(api)),
        Provider(create: (_) => MasterDataRepository(api)),
        Provider(create: (_) => InvoiceRepository(api)),
        Provider(create: (_) => TripRepository(api)),
        Provider(create: (_) => LoadingRepository(api)),
        Provider(create: (_) => SettlementRepository(api)),
        Provider(create: (_) => DashboardRepository(api)),
        Provider(create: (_) => DriverRepository(api)),
        Provider(create: (_) => IntegrationRepository(api)),

        // App-wide state
        ChangeNotifierProvider(create: (c) => AuthProvider(api, c.read<AuthRepository>())..restore()),
        ChangeNotifierProvider(create: (c) => OfflineQueue(c.read<DriverRepository>())..init()),
        ChangeNotifierProvider(create: (c) => GpsTracker(c.read<DriverRepository>())),
      ],
      child: const OlivesApp(),
    ),
  );
}

class OlivesApp extends StatelessWidget {
  const OlivesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Olives Delivery',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1F4E3D), // olive green
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      home: const RoleRouter(),
    );
  }
}

/// One app, one home per role: the login role decides which shell is shown.
/// Driver → DriverHomePage; every office role → its own shell (views/office/role_shells.dart).
class RoleRouter extends StatelessWidget {
  const RoleRouter({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.restored) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!auth.isLoggedIn) return const LoginPage();
    final role = auth.user!.role;
    return role == UserRole.driver ? const DriverHomePage() : shellFor(role);
  }
}
