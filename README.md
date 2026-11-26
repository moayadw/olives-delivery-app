# Olives Delivery Management: starter project

A full skeleton of the system described in *Olives_Delivery_Analysis_AR.pdf*:

```
olives/
├── backend/              ASP.NET Core 8 Web API + SQL Server (EF Core)
│   └── Olives.Api/
│       ├── Domain/       Entities + enums (statuses from section 10)
│       ├── Data/         DbContext (table names from section 16) + seed data
│       ├── Services/     ALL business rules live here
│       │   └── Erp/      IErpClient, MockErpClient, background ERP sync
│       ├── Controllers/  Thin API endpoints, protected by role
│       └── Dtos/         Request/response shapes
└── mobile/olives_app/    ONE Flutter app (Provider, StatelessWidget only)
    └── lib/
        ├── core/         API client, enums, config, formatters
        ├── models/       JSON models (mirror backend DTOs)
        ├── repositories/ API calls → models
        ├── services/     Offline queue, GPS tracking
        ├── providers/    Screen state (ChangeNotifier) — controllers live here
        └── views/        auth/ · office/ (Back Office) · driver/
```

The login **role** decides what the app shows: **Driver** sees the driver screens, and everyone else sees the Back Office.

---

## 1. Run the backend

**Needs:** .NET 8 SDK and SQL Server (Express or LocalDB is fine).

1. Set the connection string in `backend/Olives.Api/appsettings.json` (`ConnectionStrings:Olives`).
   - LocalDB: `Server=(localdb)\\MSSQLLocalDB;Database=OlivesDelivery;Trusted_Connection=True;TrustServerCertificate=True`
   - SQL login: `Server=localhost;Database=OlivesDelivery;User Id=sa;Password=...;TrustServerCertificate=True`
2. Run it:
   ```bash
   cd backend/Olives.Api
   dotnet restore
   dotnet run
   ```
3. Open **http://localhost:5080/swagger**.

On first run the database is created and seeded with users, warehouses, zones, vehicles and failure reasons.

**Switching to migrations (recommended once the model settles):**
```bash
dotnet tool install --global dotnet-ef
dotnet ef migrations add InitialCreate
```
After that, startup uses `Migrate()` instead of `EnsureCreated()`. Delete the dev database once before switching.

**Demo users** (password `Pass@123`): `admin`, `dispatcher`, `warehouse`, `accountant`, `manager`, `driver1`, `driver2`.

## 2. Run the Flutter app

The `lib/` folder and `pubspec.yaml` are complete. Generate the platform folders once:

```bash
cd mobile/olives_app
flutter create . --platforms=android,ios --project-name olives_app
flutter pub get
flutter run --dart-define=API_URL=http://10.0.2.2:5080   # Android emulator
# real phone: use your PC's LAN IP, e.g. http://192.168.1.20:5080
```

**Android:** add to `android/app/src/main/AndroidManifest.xml`:
```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
<uses-permission android:name="android.permission.CAMERA"/>
<!-- and on the <application> tag, for http during development: -->
android:usesCleartextTraffic="true"
```
`mobile_scanner` needs `minSdkVersion 21` or higher in `android/app/build.gradle`.

**iOS:** add `NSLocationWhenInUseUsageDescription`, `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription` to `ios/Runner/Info.plist`.

## 3. Try the full flow (about 5 minutes)

| # | Who | Where | What happens |
|---|-----|-------|--------------|
| 1 | `dispatcher` | Invoices → **Import from ERP** | 4 invoices arrive from the mock ERP (101–103 from section 08, plus 104) → **Pending** |
| 2 | `dispatcher` | Select invoices → **Create trip** | Choose driver1, a vehicle and Irbid Warehouse. Totals and the capacity warning are calculated → **Assigned** |
| 3 | `warehouse` | Trips → trip → **Loading sheet** → Start preparing | Combined sheet (e.g. orange 45 / apple 45 / water 90). Tap items or scan barcodes → Confirm |
| 4 | `driver1` | Trip → Loading sheet → Confirm | Both confirmed → **Loaded** |
| 5 | `driver1` | **Start trip** | Invoices go **Out for Delivery**, and live GPS starts |
| 6 | `driver1` | At each stop: **Check in** → Deliver | Full / partial / failed / rescheduled, signature, photos, payment → **Check out** |
| 7 | `driver1` | **End trip** | → **Settling** |
| 8 | `warehouse` | Trip → Settlement → Confirm returns | Failed invoices → **Returned** |
| 9 | `accountant` | Trip → Settlement → Confirm money → **Close** | Difference must be 0. Results are queued for the ERP |

GPS check-in is limited to 300 m from the customer (`Delivery:AllowedCheckInRadiusMeters`). The mock customers are in Irbid and Ramtha, so on an emulator either set the emulator's location near them or raise the radius while testing.

## 4. How the document maps to the code

| Section | Where |
|---|---|
| 04 Master data | `Domain/Entities/MasterData.cs`, `Data/SeedData.cs` |
| 05 Invoices (header/details) | `Entities/Invoices.cs`, `InvoiceService` |
| 06 Assignment (manual / automatic) | `TripService.CreateAsync`, `AutoAssignByZoneAsync` |
| 07 Trips (definition / totals / execution) | `Entities/Trips.cs`, `TripService` |
| 08 Loading + barcode | `LoadingService`, `views/office/loading_page.dart` |
| 09 Driver app | `DeliveryService`, `views/driver/*` |
| 10 Statuses (3 kept separate) | `Domain/Enums.cs`: `DeliveryStatus`, `PaymentStatus`, `ErpSyncStatus` |
| 11 Delivery scenarios | `DeliveryService.RecordDeliveryAsync` |
| 12 POD | `DeliveryProof`, `SaveProofAsync`, signature/photos in `delivery_page.dart` |
| 13 Dashboard | `DashboardService`, `dashboard_page.dart` |
| 14 Settlement | `SettlementService`, `settlement_page.dart` |
| 16 Tables | `OlivesDbContext.OnModelCreating` (same names) |
| 17 ERP integration | `Services/Erp/*` (idempotency key, retry, `DeliveryIntegrationLog`) |
| 19 Business rules | Enforced in services, plus unique indexes in `OlivesDbContext` |

**Business rules already enforced (section 19):** an invoice can't be on two active trips (filtered unique index plus a check); the driver can't deliver more than assigned; there's no double confirmation (one result per invoice per trip, plus `ClientRequestId` idempotency); a failure reason is required; a trip can't close until every invoice, return and amount is handled; there's an audit log and status history; GPS check-in has a radius; the ERP invoice's financial fields are never edited; data is scoped by company.

## 5. Not built yet (by phase)

- **Phase 4:** in-app map for live tracking (currently opens Google Maps), and the reports in section 15
- **Phase 5:** smart assignment (VRP, e.g. Google OR-Tools). The endpoint returns 501.
- **Phase 6–7:** customer tracking link and notifications, arrival-time prediction
- **Real ERP:** implement `IErpClient` for the company's ERP and register it in `Program.cs` instead of `MockErpClient`
- OTP for POD (the field exists, but the flow doesn't), customer delivery-time windows in planning, offline check-in, refresh tokens, and per-warehouse permissions for warehouse users

## 6. Open questions for the company (from section 20)

1. Can one invoice be split across several trips?
2. What are the returns and collection policies? Does a partial delivery create a return document or a credit note in the ERP?
3. Which ERP, and how do we connect to it (API, database views, files)?
4. Does the driver accept or reject trips, or are they assigned directly?
5. What's required for POD: signature only, a photo, a stamp photo, OTP?
6. What GPS radius is allowed for check-in?
