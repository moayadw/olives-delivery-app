# Olives Delivery — Interview Prep

*How the system works, why it is designed this way, and how to talk about it.*

> **How to use this guide.** Read Part 1 until you can say it without looking. Then read one design
> decision per day (Part 3). For each one, practise saying the four lines out loud: *what it is,
> why, what problem it solves, what goes wrong without it.* Part 4 has the questions you will most
> likely hear. Questions marked **★** are the ones to prepare first.

**Contents**

1. The project in one minute
2. Architecture overview: backend, Flutter app, how they talk
3. Design decisions (15 of them): what, why, and what goes wrong without them
4. Likely interview questions with model answers (28 questions)
5. How I'd explain my role honestly
6. Glossary
7. What to learn next, using this project

---

## 1. The project in one minute

**What it is.** Olives is a delivery-management system for **one company**, a factory or distributor.
The company owns the goods, the warehouses, the trucks and the drivers.

**What it does NOT do.** It does not sell. Selling already happens in the company's **ERP**, its main
accounting and sales system. The ERP creates the **invoice**. Olives takes that invoice and organises
**getting the goods to the customer**. At the end, it reports the result back to the ERP.

**Who uses it.**

| Role | What they do in Olives |
|---|---|
| **Dispatcher** (office) | Imports invoices, plans trips (which driver, which truck, which invoices) |
| **Warehouse** | Prepares and loads the truck, receives goods that come back |
| **Driver** | Delivers, records the result, collects the proof and the money |
| **Accountant** | Checks that the money the driver brings back is correct, closes the trip |
| **Manager** | Watches the dashboard: deliveries, failures, money, live truck positions |

**The full flow of one invoice.**

<!-- diagram:flow -->
```
ERP invoice → Pending → Assigned (on a trip) → Preparing → Loaded → Out for Delivery
  → Delivered / Partially delivered / Failed / Rescheduled → trip Settling → trip Closed → sent to ERP
```

In plain words:

1. **Import.** Olives pulls new invoices from the ERP. Each one starts as **Pending**.
2. **Plan.** The dispatcher picks invoices and puts them on a **trip** (driver + truck + warehouse).
   The invoices become **Assigned**.
3. **Load.** The warehouse sees **one combined loading sheet** for the whole trip. Both the warehouse
   and the driver confirm. The invoices become **Loaded**.
4. **Deliver.** The driver starts the trip. At each customer he **checks in** with GPS, records a
   result for each invoice, takes **proof of delivery** (signature, photos), and collects payment.
5. **End the trip.** The trip moves to **Settling**.
6. **Settle.** The warehouse confirms the returned goods. The accountant confirms the money. The trip
   closes only when the **difference is 0**.
7. **Report.** A background job sends the final results to the ERP, and it retries if the ERP is down.

**One sentence for interviews:**
> *"Olives takes invoices that the ERP already issued, plans delivery trips, tracks loading and
> delivery with proof and GPS, settles the goods and the cash at the end of each trip, and reports
> the results back to the ERP."*

---

## 2. Architecture overview

The system has two parts: a **backend** (server) and **one Flutter app** for all users.

<!-- diagram:architecture -->
```
Flutter app (Views → Providers → Repositories → ApiClient)
        │  HTTP + JSON (REST), with a JWT token in every request
        ▼
ASP.NET Core Web API (Controllers → Services → EF Core DbContext) ──► SQL Server
        │
        └─ IErpClient (Mock now, real ERP later) ◄─ ErpSyncService (background job)
```

### 2.1 Backend: ASP.NET Core 8 + EF Core + SQL Server

- **ASP.NET Core** is Microsoft's framework for building web servers in **C#**. Our server is a
  **Web API**. It does not draw web pages. It receives requests and returns **JSON** data.
- **EF Core (Entity Framework Core)** is an **ORM** (Object-Relational Mapper). We write C# classes
  (like `InvoiceHeader`) and LINQ queries. EF Core turns them into SQL tables and SQL queries.
- **SQL Server** is the database. It stores everything in tables.

The backend has clear layers:

| Folder | Job | Flutter equivalent you already know |
|---|---|---|
| `Controllers/` | Receive the HTTP request, check the role, call a service | Like a route that calls a provider method |
| `Services/` | **All business rules** (the "brain") | Like your providers / controllers |
| `Domain/Entities/` | C# classes that become database tables | Like your `models/` |
| `Dtos/` | The shape of JSON going in and out | Like `fromJson` / `toJson` classes |
| `Data/OlivesDbContext.cs` | The connection to the database, table names, indexes | Like a repository's data source |

### 2.2 Flutter app: Provider + MVC-style layers

| Layer | Folder | Job |
|---|---|---|
| **Views** | `lib/views/` | Draw the screen. Only `StatelessWidget`. |
| **Providers** (controllers) | `lib/providers/` | Hold the screen's state and actions (`ChangeNotifier`). |
| **Repositories** | `lib/repositories/` | One class per API area. They call the API and return models. |
| **Models** | `lib/models/` | Plain data classes with `fromJson`, mirroring the backend DTOs. |
| **Core / services** | `lib/core/`, `lib/services/` | API client, enums, offline queue, GPS tracker. |

The rule: **a view never calls HTTP directly.** View → Provider → Repository → ApiClient.

### 2.3 How they talk: REST + JWT

- **REST** means the app talks to the server with normal HTTP requests on clear URLs, for example
  `POST /api/trips` to create a trip, or `GET /api/invoices` to list invoices.
- At login, the server returns a **JWT** (a signed token). The app sends it in every request:

```dart
// lib/core/api_client.dart
Map<String, String> get _headers => {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
```

- The server reads the token, knows **who** you are and **what role** you have, and allows or blocks
  the request.

---

## 3. Design decisions — what, why, and what goes wrong without them

Each decision follows the same four points. Learn them in this order. It makes your answers sound
organised.

### 3.1 Header / Details tables (HF / DF)

- **What.** Each document is split into two tables. The **header** (HF) holds one row per document:
  invoice number, customer, total. The **details** (DF) hold many rows: one per item line. We do this
  for invoices (`DeliveryInvoiceHF` / `DeliveryInvoiceDF`), trips, loading, transactions and settlement.
- **Why.** One invoice has **many** lines. A database row can't hold a list, so the list goes into its
  own table, linked back by a **foreign key** (`InvoiceId`).
- **Problem it solves.** We can sum, filter and update lines one by one. Example: "delivered 80 of
  100 orange juice" changes only that line.
- **Without it.** You would need columns like `Item1, Qty1, Item2, Qty2…`, a fixed maximum number of
  lines, and no easy way to total items across invoices. The combined loading sheet would be very hard.
- **Interview tip.** The table names (`…HF`, `…DF`) come from the company's analysis document (§16),
  so the database matches the language the company already uses.

### 3.2 Trip → Stops → Invoices → Lines → Attempts

- **What.** A trip has many **stops**. A stop is **one customer visit**. A stop has one or more
  invoices. An invoice has item lines. Each delivery try is an **attempt** (`DeliveryTransaction`).
- **Why.** That is how the real world works. A customer with three invoices is visited **once**, but
  each invoice still gets **its own result**. One can be delivered while another is refused.
- **Problem it solves.** GPS check-in and the visit order belong to the **stop**. The result belongs
  to the **invoice**. Attempts keep the history: if an invoice is rescheduled and delivered on a later
  trip, that is attempt 1 and attempt 2.
- **Without it.** The driver would check in three times at the same shop, or one result would be
  forced on all of that customer's invoices.

### 3.3 Three separate statuses

- **What.** Each invoice has three independent statuses:
  `DeliveryStatus` (Pending → … → Delivered), `PaymentStatus` (NotCollected / Partially / Collected /
  Credit) and `ErpSyncStatus` (NotReady / Pending / Sent / Failed).
- **Why.** These are three different questions. *"Did the goods arrive?"*, *"Was it paid?"* and
  *"Does the ERP know?"* Each can be true or false independently.
- **Problem it solves.** An invoice can be **Delivered** and **Credit** (paid later) and **Sent**, all
  at once. The dashboard and the reports can filter on each one.
- **Without it.** One status like `DeliveredAndPaidAndSynced` explodes into many combinations, and
  you lose information. A failed ERP send would look like a failed delivery.

### 3.4 Status history and never overwriting attempts (audit trail)

- **What.** Every status change writes a row to `DeliveryStatusHistory` (from, to, who, when, note).
  Important actions also go to `AuditLogs`. Delivery attempts are **added**, never edited or deleted.
  Even removing an invoice from a trip only sets `IsActive = false`.
- **Why.** Money and goods are involved. When something goes wrong, the company must be able to answer
  *"who did what, and when?"*
- **Without it.** Disputes like *"the customer says he never received it"* can't be checked, and
  mistakes or fraud are invisible. All status changes go through one method, so nobody can forget the history:

```csharp
// Services/InvoiceService.cs — StatusService
public void SetStatus(InvoiceHeader invoice, DeliveryStatus to, int? userId, string? note = null)
{
    if (invoice.DeliveryStatus == to) return;
    db.StatusHistory.Add(new StatusHistory { InvoiceId = invoice.Id,
        FromStatus = invoice.DeliveryStatus, ToStatus = to, ChangedByUserId = userId, Note = note });
    invoice.DeliveryStatus = to;
}
```

### 3.5 Business rules in Services, thin Controllers

- **What.** Controllers are one line each: check the role, then call a service. Every rule (for
  example *"can't deliver more than assigned"*) lives in a **Service** class.
- **Why.** One rule, one place. The same rule must hold whether the request comes from the app,
  Swagger, or a future web dashboard.
- **Problem it solves.** Rules are easy to find, test and change.
- **Without it.** Rules get copied into many controllers, and one copy gets forgotten.

```csharp
// Controllers/Controllers.cs — the whole endpoint
[HttpPost("money"), Authorize(Roles = Roles.Accountant)]
public Task<SettlementDto> ConfirmMoney(int tripId) => settlement.ConfirmMoneyAsync(tripId);
```

*Flutter comparison:* it's the same idea as keeping logic in the provider and keeping the widget dumb.

### 3.6 Role-based access with JWT

- **What.** At login the server creates a **JWT** that contains the user id, company id, role, and the
  driver id for drivers. Each endpoint says which roles may call it, for example
  `[Authorize(Roles = Roles.Warehouse)]`.
- **Why.** The server must not trust the app. Anyone can send a request with a tool like Postman.
  The server checks the signed token on every request.
- **Problem it solves.** A driver can't confirm money. A dispatcher can't confirm loading. A driver
  can only see **his own** trips: the services also check `DriverId` from the token.
- **Without it.** Hiding a button in the app is not security. Someone could call the API directly.
- **Real example from this project.** A dispatcher opened the loading sheet and tapped an item. The
  server answered **403 Forbidden**, which was correct. The fix was in the app: show those buttons
  only to roles that are allowed (`canLoad` in `LoadingProvider`).

### 3.7 One app for all roles (role-based routing)

- **What.** There is one Flutter app. After login, `RoleRouter` looks at the role and shows either
  the driver screens or the office screens.

```dart
// lib/main.dart
if (!auth.isLoggedIn) return const LoginPage();
return auth.user!.role == UserRole.driver ? const DriverHomePage() : const OfficeShell();
```

- **Why.** One codebase, one build, shared models, repositories and widgets. It's less work for a
  small team.
- **Trade-off.** Office users on a phone get a smaller screen than a web dashboard would give them.
  This is still an open question for the company (§20 #7).
- **Without it.** Two apps would duplicate models and API code, and the two would slowly drift apart.

### 3.8 Offline-first driver app + `ClientRequestId` (idempotency)

- **What.** When the driver finishes a delivery, the app saves a **DeliveryPackage** (result + proof
  + payment) on the phone first (`OfflineQueue`, saved in `SharedPreferences`). Then it sends it.
  Each request carries a **`ClientRequestId`**, a GUID created on the phone.
- **Why.** Drivers lose signal all the time. A request can **reach the server**, but the answer can
  get **lost on the way back**. The phone then thinks it failed and sends it again.
- **Problem it solves.** The server sees the same `ClientRequestId` again and returns the **saved
  result** instead of creating a second record. This is called **idempotency**: doing it twice has
  the same effect as doing it once.

```csharp
// Services/DeliveryService.cs — RecordDeliveryAsync
var existing = await db.Transactions.AsNoTracking()
    .FirstOrDefaultAsync(t => t.ClientRequestId == req.ClientRequestId);
if (existing is not null) return await ExistingResultAsync(existing);
```

- **Without it.** Two delivery records for one invoice, double quantities, double money. The
  settlement would never balance.
- **Backup in the database.** A **unique index** on `ClientRequestId` makes sure that even two
  requests arriving at the same moment can't both be saved (see 3.14).

### 3.9 Combined loading sheet + optional barcode check

- **What.** The warehouse doesn't load invoice by invoice. Olives adds up every item across all the
  trip's invoices. Example: orange juice 20 + 15 + 10 = **45**. Staff tap an item when it's loaded,
  or scan barcodes. The **warehouse and the driver both confirm**. The driver can check each item
  by scanning or by counting it and ticking it.
- **Why.** That's how a warehouse actually works: it picks by product, not by paper. The double
  confirmation means both sides agree on what left the warehouse.
- **Without it.** Missing or extra cartons are found only at the customer, and nobody can say whether
  the warehouse or the driver is responsible.
- **Why barcodes are optional.** Not every product or warehouse uses barcodes. Making them required
  would block the whole process.

### 3.10 GPS check-in radius + proof of delivery (POD)

- **What.** The driver can only **check in** within `AllowedCheckInRadiusMeters` (300 m by default)
  of the customer's saved location. The server works out the distance with the Haversine formula.
  At delivery the app records **POD**: the receiver's name, the time, GPS, a signature drawn on
  screen, and photos.

```csharp
// Services/DeliveryService.cs — CheckInAsync
var distance = Geo.DistanceMeters(req.Latitude, req.Longitude, customer.Latitude.Value, customer.Longitude.Value);
if (distance > options.Value.AllowedCheckInRadiusMeters)
    throw new BusinessException($"You are {distance:0} m away from the customer.", 409);
```

- **Why.** It proves the driver was really there, and that someone really received the goods.
- **Without it.** *"I delivered it"* versus *"we never got it"* can't be settled. A driver could
  record deliveries from anywhere.
- **Honest limit.** If a customer has no saved coordinates, the GPS check is skipped. This is a known
  gap.

### 3.11 Settlement math, and why the trip can't close until the difference is 0

The example from the analysis document (§14):

| Step | Value | Meaning |
|---|---|---|
| Loaded | 10,000 | Value of all invoices on the trip |
| − Returned | 1,500 | Goods that came back (failed / partial / rescheduled) |
| = Delivered | 8,500 | What customers actually received |
| − Credit | 3,500 | Delivered to credit (آجل) customers, who pay later |
| = **Required** | **5,000** | Cash/cheques the driver **must** bring back |
| Collected | 5,000 | What the driver actually brought |
| **Difference** | **0** | Required − Collected |

```csharp
// Services/SettlementService.cs — BuildAsync
s.DeliveredValue     = Math.Round(delivered, 3);
s.ReturnedValue      = s.LoadedValue - s.DeliveredValue;
s.CreditSales        = Math.Round(credit, 3);
s.RequiredCollection = s.DeliveredValue - s.CreditSales;
s.Difference         = s.RequiredCollection - s.CollectedAmount;
```

- **Why the trip can't close until the difference is 0.** The trip is the unit of responsibility. The
  trip closes only when **every** invoice has a result, the **warehouse** confirms the returned goods
  match, the **accountant** confirms the money, and the difference is 0. Any money or goods missing
  are found **that same day**, while everyone still remembers what happened.
- **Without it.** Small shortages pile up over weeks and nobody can trace them.
- **Why "rounded to 3 decimals".** The Jordanian dinar has 1,000 fils, so 3 decimals is exact for
  the currency.

### 3.12 `IErpClient` interface + a mock ERP

- **What.** All ERP communication goes through one **interface**, `IErpClient`. Today the app uses
  `MockErpClient`, which returns fake invoices from the analysis document. A real client will
  replace it with **one line** in `Program.cs`.

```csharp
// Program.cs
// ERP: swap MockErpClient for the real client once the company confirms which ERP and how to connect.
builder.Services.AddScoped<IErpClient, MockErpClient>();
```

- **Why.** The company **hasn't decided** which ERP, or how to connect (API, database views, or
  files). We didn't want that to block the whole project.
- **Problem it solves.** All the business logic is built and tested now. The rest of the code only
  knows the interface, so it doesn't care which ERP is behind it.
- **Without it.** ERP code would be mixed into the services, and changing the ERP would mean
  rewriting them.
- **Concept to name in the interview:** this is **dependency injection** plus **programming to an
  interface**. In Flutter terms, it's like giving a provider an abstract repository so you can pass
  a fake one in tests.

### 3.13 Background ERP sync with retry + integration log

- **What.** `ErpSyncService` is a **background service**: a loop that runs inside the server every
  60 seconds. It finds closed-trip invoices with `ErpSyncStatus = Pending` or `Failed`, sends them,
  and writes every request and response to `DeliveryIntegrationLog`. It retries up to
  `ErpMaxRetries` (5).
- **Why.** The ERP can be slow or offline. The accountant shouldn't have to wait for it to close a
  trip.
- **Idempotency again.** Each send uses the key `inv-{invoiceId}-trip-{tripId}`. If we send twice
  (for example, after a timeout), the ERP should treat it as **one** document.
- **Without it.** Closing a trip would fail whenever the ERP is down. Lost sends would leave the ERP
  and Olives disagreeing, with no record of why.
- **Known improvement.** The job takes 50 invoices with no fixed order. Invoices that used up their
  retries still get picked and skipped every time, so a fix is to order the query and leave those out.

### 3.14 Database transactions and unique indexes (bugs found in the review)

A code review plus an end-to-end test found real bugs. This is great interview material, because it
shows you can **find** problems, not only write features.

| Bug | What went wrong | Fix |
|---|---|---|
| **End trip crashed (500)** | An EF Core query used `.Include()` after `.Select()`. EF can't turn that into SQL. No trip could ever be settled. | Rewrote the query: start from `Invoices`, `Include(Lines)`, then filter. |
| **Double delivery in parallel** | 6 parallel "Delivered" requests → **5 records saved** for one invoice. The settlement showed 604.8 delivered for a 151.2 invoice. The rule was only an "if exists" check in code, so it had a **race condition**. | Added a **unique index** on `(InvoiceId, TripId)`. The database now refuses the second row. The code catches `DbUpdateException` and returns the saved result (same request) or 409 (different request). |
| **Half-saved trip** | Creating a trip saved the trip first and then checked the invoices. A failure left an empty trip and an invoice stuck as Assigned. | Wrapped it in a **database transaction**: everything is saved, or nothing is. |
| **Over-collection race** | Two payments at once could both pass the "not more than delivered" check. | Lock the invoice row (`UPDLOCK`) inside a transaction, so the checks run one at a time. |

```csharp
// Data/OlivesDbContext.cs — the database itself enforces the rules
m.Entity<TripInvoice>().HasIndex(x => x.InvoiceId).IsUnique().HasFilter("[IsActive] = 1"); // one ACTIVE trip per invoice
m.Entity<DeliveryTransaction>().HasIndex(x => new { x.InvoiceId, x.TripId }).IsUnique(); // one result per invoice per trip
```

```csharp
// Data/OlivesDbContext.cs — all-or-nothing helper
public async Task<T> InTransactionAsync<T>(Func<Task<T>> work)
{
    if (Database.CurrentTransaction is not null) return await work();
    await using var tx = await Database.BeginTransactionAsync();
    var result = await work();
    await tx.CommitAsync();
    return result;          // an exception before Commit = everything rolled back
}
```

- **The lesson to say in an interview:** *"An `if (exists) throw` check in code is not enough when two
  requests arrive at the same time. Both can pass the check before either one saves. The database
  must enforce the rule with a unique index, and the code must handle that error gracefully."*
- **Still open (honest):** the driver can add a payment after the trip has ended, and a closed trip
  can still be re-confirmed. Both are known, and the fix is to check the trip status first.

### 3.15 Flutter: StatelessWidget only + all state in Providers

- **What.** No `StatefulWidget`, no `setState`. Every screen looks like this:

```dart
// lib/views/office/loading_page.dart
return ChangeNotifierProvider(
  create: (c) => LoadingProvider(c.read<LoadingRepository>(), tripId,
      asDriver: asDriver, canLoad: asDriver || c.read<AuthProvider>().user?.role == UserRole.warehouse)..load(),
  child: const _LoadingView(),
);
```

Even `TextEditingController` and `SignatureController` live in the provider and are disposed in
its `dispose()`. A shared mixin `AsyncState` gives every provider `busy`, `error` and `run()`:

```dart
// lib/providers/base.dart
Future<bool> run(Future<void> Function() task) async {
  _busy = true; _error = null; safeNotify();
  try { await task(); return true; }
  catch (e) { _error = e.toString().replaceFirst('Exception: ', ''); return false; }
  finally { _busy = false; safeNotify(); }
}
```

- **Why.**
  - **Separation.** Widgets only draw. Logic is in one testable class without any UI.
  - **Consistency.** Every screen handles loading and errors the same way.
  - **Testability.** You can unit-test a provider without building widgets.
  - **No hidden state.** Nothing important hides inside a widget's `State` object.
- **Cons, be honest about them.**
  - More boilerplate: a provider class even for small screens.
  - Controllers like `TextEditingController` need careful disposal in the provider.
  - Animations normally need a `TickerProvider`, which belongs to `StatefulWidget`. That's harder
    with this rule.
  - For very small local state, like a checkbox, a provider can feel heavy.
- **`watch` vs `read`.** In `build` use `context.watch<T>()` so the widget rebuilds on changes. In
  callbacks such as `onPressed` use `context.read<T>()`, because you only want to call a method, not
  listen.

---

## 4. Likely interview questions, with short model answers

**★ = expect this one. Prepare it first.**

### 4.1 Flutter questions

**★ Q1. Why did you use Provider for state management?**
It's simple and officially recommended, and it fits an MVC style: providers are the controllers.
Each screen gets its own `ChangeNotifierProvider`. App-wide things (auth, offline queue, GPS) sit in
a `MultiProvider` in `main.dart`.

**★ Q2. Why only StatelessWidget? How do you handle a text field?**
All state is in the provider, so widgets only draw. The `TextEditingController` is a field in the
provider and is disposed in the provider's `dispose()`. The widget gets it with
`context.read<Provider>().controller`.

**★ Q3. What is the difference between `context.watch` and `context.read`?**
`watch` subscribes: the widget rebuilds when the provider calls `notifyListeners()`. Use it in
`build`. `read` gets the object once without listening. Use it in callbacks like `onPressed`.

**★ Q4. How does the app work offline?**
A delivery is saved as a `DeliveryPackage` in `SharedPreferences` before it is sent. A queue retries
it. Each package has a `ClientRequestId`, so resending never creates duplicates on the server.

**Q5. How does the app know which screens to show?**
After login the JWT response includes the role. `RoleRouter` in `main.dart` shows `DriverHomePage`
for drivers and `OfficeShell` for everyone else.

**Q6. How do you handle loading and errors on every screen?**
With the `AsyncState` mixin. `run()` sets `busy`, catches the exception and stores `error`. Views
show a spinner or an `ErrorBanner` using shared widgets like `AsyncBody`.

**Q7. How does the app reach the server on the emulator?**
`--dart-define=API_URL=http://10.0.2.2:5080`. `10.0.2.2` is the Android emulator's special address
for the host computer's localhost. On a real phone you use the PC's local network IP.

**Q8. Where is the token stored, and is that secure?**
In `SharedPreferences`, together with the user session. Honest answer: for production I would move
it to `flutter_secure_storage` (Keychain / Keystore) and add refresh tokens.

### 4.2 Backend / API questions

**★ Q9. Why are controllers so small?**
So business rules live in one place, the services. Controllers only map the URL, check the role and
call a service. That makes the rules easy to find and test.

**★ Q10. How does authentication and authorization work?**
Login checks the password hash and returns a signed JWT (12-hour expiry) with the user id, company,
role and driver id. Every endpoint has `[Authorize(Roles = …)]`. Services also check ownership, for
example that a driver only sees **his** trips.

**★ Q11. What is idempotency, and where do you use it?**
Doing the same request twice has the same result as doing it once. We use `ClientRequestId` for
deliveries and payments from the phone, and an idempotency key for ERP sends.

**Q12. How are errors returned to the app?**
Services throw `BusinessException(message, statusCode)`. A middleware catches it and returns
`{ "error": "…" }` with the right HTTP status (400, 403, 404, 409). The Flutter `ApiClient` turns
that into an `ApiException` with the message.

**Q13. What is dependency injection, and where do you use it?**
The framework creates objects and passes them in, instead of each class creating its own. Example:
`TripService(OlivesDbContext db, StatusService status, CurrentUser me)`. It's registered in
`Program.cs`, which makes swapping the ERP client a one-line change.

**Q14. What does the background service do?**
`ErpSyncService` runs inside the server every 60 seconds. It sends closed-trip results to the ERP,
retries failures up to 5 times, and logs every request and response.

**Q15. What HTTP status do you use when a rule is broken?**
400 for bad input, for example "failure reason required". 403 for "not allowed". 404 for "not
found". 409 **Conflict** when the request is valid but clashes with the current state, for example
"trip is not in progress" or "already recorded".

### 4.3 Database questions

**★ Q16. Why split invoices into header and detail tables?**
One invoice has many lines. The header holds invoice-level data. The details hold one row per item,
linked by a foreign key. That's normal **normalisation**.

**★ Q17. How do you make sure an invoice is on only one active trip?**
A **filtered unique index** on `DeliveryTripsDF(InvoiceId) WHERE IsActive = 1`, plus a check in the
service. When an invoice is removed, the row is not deleted. We set `IsActive = false`, so history
stays and the invoice can be planned again.

**★ Q18. Tell me about a bug you found.**
Parallel delivery requests created 5 records for one invoice, because the "already exists" check ran
before either request saved. I fixed it with a unique index on `(InvoiceId, TripId)`, and the code
catches the duplicate-key error. I proved it with a test that sends 6 requests at the same time.

**Q19. What is a transaction, and where did you need one?**
A group of database changes that succeed together or fail together. Creating a trip saves the trip,
its stops and its invoice links. Without a transaction, one bad invoice left a half-created trip.

**Q20. Why "never delete" delivery data?**
It's an audit trail for money and goods. All foreign keys are `Restrict` (no cascade delete).
We deactivate rows instead of deleting them, and status changes are written to a history table.

**Q21. What's the difference between `EnsureCreated()` and migrations?**
`EnsureCreated()` builds the database once from the model and never changes it later. **Migrations**
are versioned change scripts. Lesson learned: a new index didn't appear in the existing dev database,
because `EnsureCreated()` doesn't update it. That's why we plan to switch to migrations.

### 4.4 System design questions

**★ Q22. Walk me through what happens when a driver records a delivery.**
The app saves a package offline and sends `POST /api/driver/deliveries` with a `ClientRequestId`.
The server checks: the role, that it's the driver's active trip, that the trip has started, that he
checked in, that there's no earlier result, and the quantity rules. Then it saves the attempt,
updates the delivered and returned quantities, and writes status history, all in one save. Then the
app uploads the POD and the payment.

**★ Q23. What happens if the ERP is down?**
Nothing blocks. Trips still close. Invoices wait with `ErpSyncStatus = Pending`. The background job
retries, and every try is logged. After 5 failures the invoice shows up for manual attention.

**★ Q24. How would you scale this to many companies or many drivers?**
Data is already scoped by `CompanyId` from the JWT. I'd fix the places that aren't scoped yet
(dashboard, proof files). I'd also add paging to lists, keep GPS logs in a separate store or
archive them, and run the ERP sync as a separate worker.

**Q25. How would you add smart route planning?**
That's a **Vehicle Routing Problem**. Use a solver like Google OR-Tools with the customers'
coordinates, delivery time windows and truck capacity. The endpoint already exists and returns 501
(Not Implemented) as a placeholder.

**Q26. What would you improve first?**
Block payments after a trip ends, and block changes to closed trips. Fix the decimal rounding
between collections and settlement. Switch to EF migrations. Use secure token storage and refresh
tokens. Add automated tests to CI (the end-to-end script already exists).

**Q27. Why one app for office and drivers instead of a web dashboard?**
It's faster to build and maintain one codebase, and the models and API code are shared. The
trade-off is a small screen for office work. If the company prefers a web dashboard, Flutter can
target web from the same code.

**Q28. How do you prevent a driver from faking a delivery?**
GPS check-in within 300 m, GPS recorded on the attempt, a signature and photos as proof, the server
checking that it's his own trip, and the end-of-day settlement where the warehouse and the
accountant must agree.

---

## 5. How I'd explain my role honestly

> *"I built the Flutter app myself: the screens, the Provider-based state, the repositories, the
> offline queue, and the role-based routing. The ASP.NET Core backend was built with AI assistance.
> I didn't just accept it. I reviewed it, I tested the full flow end to end, and I worked through
> the bugs we found, like the race condition that created duplicate deliveries and the trip that
> could be half-saved. I understand the architecture and the business rules: why the statuses are
> separate, why the settlement must reach zero, why the server checks the roles. C# is new for me,
> and I'm learning it through this project. Because I already think in layers from Flutter, the
> backend structure made sense to me quickly. Controllers are like routes, services are like my
> providers, and entities are like my models."*

Tips:

- **Never pretend** you wrote code you didn't. Interviewers respect honesty and **understanding**
  more than authorship.
- Show understanding with **one concrete detail**, for example *"the unique index on (InvoiceId,
  TripId)"*. Concrete details are what convince people.
- If asked something you don't know, say: *"I haven't done that yet. Here's how I'd find out…"*

---

## 6. Glossary

| Word | Simple meaning |
|---|---|
| **ERP** | The company's main business system for sales, accounting and stock. It creates the invoices. |
| **Invoice** | A confirmed, billed sale. In Olives it is not an order. The customer already bought; we only deliver. |
| **POD** | Proof of Delivery: receiver name, time, GPS, signature and photos showing the goods were received. |
| **Idempotency** | Sending the same request twice has the same effect as sending it once. No duplicates. |
| **JWT** | JSON Web Token. A signed text the server gives you at login. It says who you are and your role. The server can check it wasn't changed. |
| **Transaction** | A group of database changes that either all succeed or all fail. Nothing is half-saved. |
| **Foreign key** | A column that points to a row in another table, e.g. `InvoiceLine.InvoiceId` → `InvoiceHeader.Id`. |
| **Index** | A lookup structure that makes searching fast. A **unique** index also forbids duplicate values. |
| **Migration** | A versioned script that changes the database structure step by step, like git commits for the schema. |
| **REST** | A style of web API: resources at URLs (`/api/trips`) and HTTP verbs (GET, POST, PUT, DELETE). |
| **DTO** | Data Transfer Object. A simple class that defines the JSON shape sent to or from the API. |
| **Dependency injection** | The framework creates the objects a class needs and passes them in, so they're easy to swap or fake. |
| **Background service** | Code that runs on its own inside the server, in a loop or on a timer, without a user request. |
| **Race condition** | Two operations running at the same time, where the result depends on which finishes first. |
| **ORM** | Object-Relational Mapper (EF Core). Lets you use C# classes and queries instead of writing SQL by hand. |
| **Middleware** | Code that every request passes through, e.g. our error handler that turns exceptions into JSON. |

---

## 7. What to learn next, using this project

### 7.1 C# basics, with examples from our code

| Topic | Where to look | What to understand |
|---|---|---|
| **Classes, properties, nullable `?`** | `Domain/Entities/Invoices.cs` | `public int? FailureReasonId { get; set; }`. The `?` means it can be null, like Dart. |
| **Computed property** | `InvoiceLine.QtyRemaining` | `=> QtyOrdered - QtyDelivered - QtyReturned`. Same as a Dart getter. |
| **Records (DTOs)** | `Dtos/Dtos.cs` | `public record CheckInRequest(double Latitude, double Longitude);`. Short, immutable data classes. |
| **async / await / Task** | Any service | `Task<T>` is C#'s `Future<T>`. `await` works the same as in Dart. |
| **LINQ** | `TripService.ListAsync` | `.Where()`, `.Select()`, `.OrderBy()`. Like Dart's `where` / `map`, but EF turns them into SQL. |
| **Primary constructors + DI** | `public class TripService(OlivesDbContext db, …)` | The parameters are injected by the framework. |
| **Exceptions** | `Common/Common.cs` | `BusinessException`, and how the middleware turns it into JSON. |
| **Attributes** | `[HttpPost]`, `[Authorize(Roles = …)]` | Like Dart annotations (`@override`), but the framework reads them to route and secure requests. |

**Exercise:** add a new endpoint `GET /api/trips/{id}/summary` that returns a record with the
counts of delivered, failed and rescheduled invoices. Put the logic in `TripService`, add a one-line
controller, and try it in Swagger.

### 7.2 SQL basics on our real tables

Open SSMS and run these on `OlivesDelivery`:

```sql
SELECT ErpInvoiceNo, DeliveryStatus, PaymentStatus FROM DeliveryInvoiceHF;
SELECT h.ErpInvoiceNo, d.QtyOrdered, d.QtyDelivered
FROM DeliveryInvoiceHF h JOIN DeliveryInvoiceDF d ON d.InvoiceId = h.Id;   -- header + details
SELECT DeliveryStatus, COUNT(*) FROM DeliveryInvoiceHF GROUP BY DeliveryStatus; -- what the dashboard does
```

Learn: `SELECT`, `WHERE`, `JOIN`, `GROUP BY`, `ORDER BY`, primary and foreign keys, indexes, and
what a **unique** and a **filtered** index are. Look at `sys.indexes` to see the indexes EF created.

### 7.3 EF Core basics

| Concept | In our code | Lesson |
|---|---|---|
| `DbContext` / `DbSet` | `OlivesDbContext` | Each `DbSet<T>` is a table. |
| `Include` | `db.Invoices.Include(i => i.Lines)` | Loads related rows. **Put it before `Select`.** That was our crash bug. |
| `AsNoTracking()` | Read-only queries | Faster when you won't change the data. |
| `SaveChangesAsync()` | End of every write | One call = one transaction for all the tracked changes. |
| Indexes in `OnModelCreating` | Business-rule indexes | Rules the database enforces, even during race conditions. |
| **Migrations** | Not yet; we use `EnsureCreated()` | Next step: `dotnet ef migrations add InitialCreate`. |

**Exercise:** switch the project to migrations. Delete the dev database, run
`dotnet ef migrations add InitialCreate`, run the app, then add a small column through a second
migration. This is the most useful backend skill for your first job.

### 7.4 A suggested 4-week plan

1. **Week 1.** C# syntax (Microsoft Learn: *"Take your first steps with C#"*). Read `Common.cs`,
   `Enums.cs` and `Entities/`.
2. **Week 2.** ASP.NET Core Web API basics. Follow one request through `Controllers.cs` → a service
   → the database. Use Swagger.
3. **Week 3.** SQL and EF Core: the queries above, `Include`, LINQ, migrations.
4. **Week 4.** Fix one open issue yourself, for example blocking payments after the trip ends,
   and add a test for it to the end-to-end script.

---

*Good luck. You know this system better than you think: you watched it break and you watched it get
fixed. Say that story.*
