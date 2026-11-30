# CLAUDE.md — Olives Delivery Management

Context for Claude (VS Code extension / Claude Code). Read this before changing anything.

## What this project is

**Olives** is an internal delivery-management system for ONE company (a factory/distributor) that owns
the goods, the warehouses, the trucks and the drivers. The company already sells through its **ERP**
(accounting/sales system). Olives does NOT sell — it organises **delivering** the goods on invoices the
ERP has already issued, then reports the results back to the ERP.

Source of truth for requirements: the analysis document *Olives_Delivery_Analysis_AR.pdf* (Arabic).
Section numbers below (§05, §19…) refer to it.

```
ERP issues invoice → Olives imports it (Pending) → dispatcher puts it on a trip (Assigned)
→ warehouse prepares & loads, warehouse + driver confirm (Preparing → Loaded)
→ driver starts trip (Out for Delivery) → at each customer: check-in (GPS), result per invoice,
  proof of delivery, payment → driver ends trip (Settling)
→ warehouse confirms returns, accountant confirms money, difference = 0 → trip Closed
→ results sent to ERP (background, idempotent)
```

### Key domain facts (don't get these wrong)
- **Invoice ≠ order ≠ receipt.** The invoice is a confirmed, billed sale from the ERP. No customer
  "accept" step exists. Olives never edits the invoice's financial data (prices, totals) — only
  delivery-side fields (statuses, delivered/returned quantities).
- **المندوب = the driver.** Company employee; trips are *assigned* to him (no accept/reject step yet).
- **Dispatcher** (office) plans trips. **Warehouse** prepares/loads and receives returns.
  **Accountant** confirms money. **Manager** watches the dashboard.
- **Trip (1) → Stops/customer visits (N) → Invoices (N) → Item lines (N) → Delivery attempts.**
  One stop per customer; several invoices of the same customer share one visit, each keeps its own result.
- **Combined loading sheet**: all invoice lines of a trip summed per item (e.g. orange 20+15+10 = 45).
  Barcode verification is optional.
- **Results at the customer**: Delivered / PartiallyDelivered (e.g. 80 of 100, 20 returned) /
  FailedDelivery (reason required) / Rescheduled (new date; invoice freed for another trip at close).
- **POD (proof of delivery)**: receiver name, time, GPS, signature (drawn on screen), photos, optional OTP.
- **Money**: the driver collects the CUSTOMER's payment for the company (not his pay). Credit (آجل)
  customers pay nothing on delivery. No commission anywhere — it's one company.
- **Settlement (§14)**: loaded 10,000 → returned 1,500 → delivered 8,500 → credit 3,500
  → required 5,000 → collected 5,000 → difference 0. Trip closes only when both confirm and diff = 0.
- **Three separate statuses per invoice** (§10 note): DeliveryStatus, PaymentStatus, ErpSyncStatus.

### Business rules (§19) — already enforced, keep them
- An invoice can be on only one **active** trip (filtered unique index on `DeliveryTripsDF.InvoiceId WHERE IsActive=1` + service check).
- Can't deliver more than assigned; for partial, delivered + returned = remaining, per line.
- No double confirmation: one result per invoice per trip — unique index on `DeliveryTransactionsHF(InvoiceId, TripId)`
  + service check; `ClientRequestId` (GUID from the phone) makes delivery/collection calls idempotent for offline sync.
  Parallel duplicates are caught as `DbUpdateException` (`DbErrors.IsUniqueViolation`) → same request returns the saved
  result, a different request gets 409.
- Failure reason required; reschedule date required.
- Trip can't close before every invoice, return and amount is handled.
- Every attempt and status change is kept (`DeliveryStatusHistory`, `AuditLogs`) — never overwrite history.
- GPS check-in must be within `Delivery:AllowedCheckInRadiusMeters` (default 300 m).
  ⚠ Currently OFF for testing: `Delivery:EnforceCheckInRadius = false` in appsettings.json — check-in always succeeds
  (GPS + distance are still saved when the phone sends them; the app checks in even without a GPS fix). Set to `true` to enforce again.
- Multi-company: queries are scoped by `CompanyId` from the JWT.

## Repository layout

```
olives/
├── CLAUDE.md                 ← this file
├── README.md                 ← setup + full test walkthrough
├── docs/                     Olives_Interview_Prep.md/.pdf + build_pdf.py (md → HTML → PDF via headless Chrome)
├── backend/                  ASP.NET Core 8 Web API + EF Core + SQL Server
│   ├── Olives.sln
│   └── Olives.Api/
│       ├── Program.cs        DI, JWT, Swagger, DB create/migrate + seed
│       ├── appsettings.json  connection string, JWT, Delivery options
│       ├── Common/           BusinessException + middleware, DbErrors (unique-violation check), CurrentUser (claims), Roles, Geo, DeliveryOptions
│       ├── Domain/Enums.cs   DeliveryStatus (IDs match §10), PaymentStatus, ErpSyncStatus, TripStatus, PaymentMethod, UserRole
│       ├── Domain/Entities/  MasterData, Invoices (HF/DF), Trips (HF/DF, Stops, Loading), Delivery (Transactions, Proof, Collections, Settlement), Tracking (GPS, IntegrationLog, AuditLog)
│       ├── Data/             OlivesDbContext (table names = §16, InTransactionAsync helper), SeedData
│       ├── Dtos/Dtos.cs      all request/response records
│       ├── Services/         ALL business logic
│       │   ├── InvoiceService.cs     ERP import, list/detail, cancel; StatusService (status + history + audit); Mapping
│       │   ├── TripService.cs        manual create, add/remove invoice, reorder stops, cancel, auto-assign by zone, totals, warnings
│       │   ├── LoadingService.cs     combined sheet, barcode scan, manual qty, warehouse/driver confirm
│       │   ├── DeliveryService.cs    driver: my trips, start, check-in/out, record delivery, POD upload, collections, end trip, GPS
│       │   ├── SettlementService.cs  build/get, confirm returns, confirm money, close
│       │   ├── AuthAndDashboard.cs   JWT login; dashboard KPIs + live positions
│       │   └── Erp/                  IErpClient, MockErpClient (fake ERP data: invoices 101–104 + 5 NEW random invoices on every import, for testing), ErpSyncService (BackgroundService)
│       └── Controllers/Controllers.cs  thin controllers, [Authorize(Roles=…)]
└── mobile/olives_app/        ONE Flutter app for all roles
    ├── pubspec.yaml          provider, http, shared_preferences, intl, uuid, geolocator, url_launcher, image_picker, signature, mobile_scanner
    └── lib/
        ├── main.dart         MultiProvider (repos + Auth + OfflineQueue + GpsTracker); RoleRouter: Driver → DriverHomePage, office roles → shellFor(role)
        ├── core/             api_client (JWT, ApiException), enums (match backend names + role permissions), config (API_URL), formatters
        ├── models/models.dart        fromJson models mirroring backend DTOs (+ IntegrationLogEntry, TripCollection)
        ├── repositories/             one class per API area (+ IntegrationRepository); providers never call http directly
        ├── services/                 offline_queue (DeliveryPackage: result + POD + payment, persisted in SharedPreferences), location_service (+ GpsTracker)
        ├── providers/                base.dart (AsyncState mixin: busy/error/run), auth, office_providers, driver_providers
        └── views/
            ├── auth/login_page.dart
            ├── office/   role_shells (one shell per office role + shared RoleShell scaffold),
            │             invoices, create_trip, trips (TripsPage + TripQueueTab), trip_detail, loading_page (+ScanPage, shared with driver),
            │             settlement (returnsOnly mode for warehouse), dashboard, live_map, collections, erp_log
            ├── driver/   driver_home, driver_trip (stops, check-in/out, start/end), delivery_page (result, qty, reason, POD, payment)
            └── widgets/  common.dart (StatusChip, TripStatusChip, AsyncBody, ErrorBanner, InfoRow, SectionCard, StatTile, UserMenu, showSnack, confirmDialog)
                          motion.dart (FadeSlideIn, PopIn, CountUp, AnimatedBar, SwapIn, DecorCircles, SmoothPageTransitionsBuilder)
```

## Per-role screens (Flutter)

Each role has its OWN home with only the screens for its job. `RoleRouter` (main.dart) picks it;
the shells are in `views/office/role_shells.dart`.

| Role | Shell | Tabs | Actions |
|---|---|---|---|
| Dispatcher | `DispatcherShell` | Pending invoices · Trips · Live map | Import from ERP, create trips, reorder stops, remove invoices, cancel trips |
| Warehouse | `WarehouseShell` | To load (Assigned/Loading → opens loading sheet) · Returns (Settling → opens settlement in `returnsOnly` mode) | Start preparing, count/scan, confirm loading; confirm returns |
| Accountant | `AccountantShell` | To settle (Settling → opens settlement) · Collections (closed trips + amounts, by date) | Confirm money, close trip |
| Manager | `ManagerShell` | Dashboard · Live map · Trips | None — read-only (trip detail shows no buttons) |
| Admin | `AdminShell` | Same as dispatcher + ERP log (`GET /api/integration/log`) | Dispatcher actions + close trip |
| Driver | `DriverHomePage` | Driver screens (unchanged) | Loading confirm, start/end trip, check-in/out, deliveries, POD, payments |

**Rule: a role must never see a button the backend would refuse.** What each role may DO is defined once,
as getters on `UserRole` in `core/enums.dart` (`canPlan`, `canLoad`, `canConfirmReturns`, `canConfirmMoney`,
`canCloseTrip`, `canViewErpLog`), mirroring the backend's `[Authorize(Roles=…)]`. Views check these getters —
never compare roles directly. If you change a backend role attribute, change the getter too.

- Live map is a list of the latest driver positions (refreshes every 30 s, opens Google Maps) — the in-app map is Phase 4.
- Invoice list items carry `activeTripNo`: a Rescheduled invoice stays on its trip until that trip is closed, so the
  app only lets you select invoices with no active trip (`InvoicesProvider.canSelect`).
- Redelivery ("Send missing items"): `POST /api/invoices/{id}/redeliver` on a PartiallyDelivered invoice whose trip is
  Closed moves chosen returned qty back to remaining (`QtyReturned -= qty`) and sets it Rescheduled. Everything
  downstream works on **remaining** quantities: trip totals (`Mapping.Remaining`), loading sheet, driver lines/amount,
  and settlement `LoadedValue = trip.TotalValue`. Never use the full invoice total for what is on a truck.
- New-trip alerts are in-app only (no push yet): `NewItemsWatch` mixin (`providers/base.dart`) polls every 30 s and
  shows `NewAlertBanner` + sound/vibration. Used by `DriverTripsProvider` and `TripsProvider(alertFor: …)`
  (warehouse "To load", accountant "To settle"). Real push (Firebase) would need a Firebase project.
- Work-queue tabs (`TripQueueTab`) each own a `TripsProvider` with a status filter, so one shell can have several trip lists.
- Collections loads one settlement per closed trip (fine per day; a summary endpoint would be better at scale).

## Coding rules (follow these)

### Flutter
- **Use ONLY `StatelessWidget`. Never `StatefulWidget`, never `setState`.** This is a hard requirement.
- All state lives in a `ChangeNotifier` provider (MVC-style: views / providers = controllers / repositories / models).
  `TextEditingController`, `SignatureController`, selections, nav index, loading/error → in the provider, disposed in `dispose()`.
- Screen-level provider pattern: the page widget wraps its view in
  `ChangeNotifierProvider(create: (c) => XProvider(c.read<XRepository>(), …)..load(), child: const _XView())`.
- Use the `AsyncState` mixin (`run(() async {...})`, `busy`, `error`) for every async action.
- Views: `context.watch<T>()` to rebuild, `context.read<T>()` inside callbacks.
- Enum string values must match the backend exactly (`DeliveryStatus.api`).
- Driver write actions (delivery, POD, payment) go through `OfflineQueue.submit(DeliveryPackage)`.
- Show/hide action buttons with the `UserRole.can…` permission getters (see "Per-role screens").
- Colours/shapes come from `core/theme.dart` (`AppColors`, `AppTheme.light()`). Animations come from
  `views/widgets/motion.dart` — implicit animations only (`TweenAnimationBuilder`, `AnimatedFoo`, `AnimatedSwitcher`),
  so no controllers and no StatefulWidget. Lists: wrap items in `FadeSlideIn(key: ValueKey(id), index: i)`.
  Page transitions are set once in the theme (`SmoothPageTransitionsBuilder`).
- Every `AppBar` gets `flexibleSpace: const BrandHeader()` (green gradient band, white text — see `common.dart`);
  anything coloured placed in AppBar actions needs a white backing to stay readable.

### Backend
- Business rules go in **Services**, never in controllers. Controllers stay one-liners with role attributes.
- Throw `BusinessException(message, statusCode)` / `NotFoundException` — the middleware returns `{ "error": "…" }`.
- Every delivery-status change goes through `StatusService.SetStatus` (writes history).
- Never hard-delete delivery data; deactivate (`TripInvoice.IsActive = false`) instead. All FKs are `Restrict`.
- Keep table names from §16 (`DeliveryInvoiceHF`, `DeliveryTripsDF`, …).
- Enums serialize as strings (`JsonStringEnumConverter`).
- Multi-step writes go in one transaction: `db.InTransactionAsync(...)` (joins an open transaction if nested).
- Rules that must hold under parallel requests need a **unique index** + catching `DbUpdateException`
  (`DbErrors.IsUniqueViolation`), not only an "if exists" check.

## Running locally (Windows dev machine)
- SQL Server 2025 Express, instance `localhost\SQLEXPRESS` (Windows auth). SSMS installed.
- Connection string: `Server=localhost\\SQLEXPRESS;Database=OlivesDelivery;Trusted_Connection=True;TrustServerCertificate=True`
- `cd backend/Olives.Api && dotnet run` → http://localhost:5080/swagger
- DB is created with `EnsureCreated()` + seeded on first run (switches to `Migrate()` once migrations exist:
  `dotnet ef migrations add InitialCreate` — delete the dev DB once when switching).
  ⚠ `EnsureCreated()` never changes an existing DB: new indexes (e.g. `IX_DeliveryTransactionsHF_InvoiceId_TripId`)
  must be added by hand or by recreating the dev DB.
- Demo users (password `Pass@123`): admin, dispatcher, warehouse, accountant, manager, driver1, driver2.
- Test order in Swagger: login dispatcher → Authorize → `POST /api/invoices/import` → `GET /api/invoices`
  → `POST /api/trips` → (warehouse) loading start/qty/confirm → (driver1) loading confirm, start, check-in,
  `POST /api/driver/deliveries`, end → (warehouse) settlement returns → (accountant) money, close.
- Flutter: platform folders exist; Android permissions + `usesCleartextTraffic` are in the manifest; minSdk = Flutter default (24).
  Emulator AVD `olives_pixel` (Pixel 6, API 34). Run `flutter run --dart-define=API_URL=http://10.0.2.2:5080`.
  Run only ONE `flutter run` at a time (two builds in parallel corrupt `build/`).

## Current status
- ✅ Backend runs; DB created and seeded; full flow tested end to end (import → close → ERP sync).
- ✅ Review fixes in: settlement query (EF Include-after-Select crash), double delivery race (unique index),
  half-saved trip (transaction), over-collection race (row lock).
- ✅ Flutter app compiles (`flutter analyze`: 0 errors / 0 warnings) and runs on the emulator; per-role shells.
- ⏳ Open (from the review): collections allowed after a trip ends (#4); returns/money re-confirmable on a closed trip (#5);
  decimal rounding between collections and settlement; company scoping on dashboard / proof files; ERP sync `Take(50)` without ordering.

## Not built yet (by phase, §18)
- Phase 4: in-app map for live tracking (now a list that opens Google Maps), reports (§15).
- Phase 5: smart assignment = Vehicle Routing Problem (e.g. Google OR-Tools); endpoint returns 501.
- Phase 6–7: customer tracking link / notifications, ETA prediction.
- Real ERP client (implement `IErpClient`, swap in Program.cs) — ERP type and connection method not decided.
- OTP flow for POD, customer delivery-time windows in planning, offline check-in, refresh tokens,
  per-warehouse permissions for warehouse users.

## Open questions for the company (§20)
1. Can one invoice be split across several trips?
2. Returns & collection policy — does a partial delivery create a return doc / credit note in the ERP?
3. Which ERP, and how to connect (API, DB views, files)?
4. Should drivers accept/reject trips, or are they assigned directly?
5. POD requirements: signature only, photo, stamp photo, OTP?
6. Allowed GPS radius for check-in?
7. Back Office as web dashboard, desktop, or inside the same mobile app (current choice: same app, one shell per role)?
