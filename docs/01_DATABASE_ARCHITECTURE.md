# 01 — Database Architecture (Hive) — ResQDrive
Owner: Beshoy (Member 3) · Status: Step 1 — Architecture (no code yet) · Updated: added Supabase account + sync (see `06_SUPABASE_CLOUD_SYNC.md`)

> Format: every explanation is written twice — English first, then Arabic. Technical terms stay in English.
> الشكل: كل شرح مكتوب مرتين — الإنجليزي أولًا ثم العربي. المصطلحات التقنية تبقى بالإنجليزية.

---

## 0. What I found in your team's zip (facts, not opinions)

| Finding | Why it matters for the database |
|---|---|
| The app is **UI only**. `pubspec.yaml` has no dependencies. All state is `setState` inside `_MainScreenState` (`lib/main.dart`, using `part of` files). | There is no data layer yet. The DB must be a separate library (`lib/data/`) that the UI calls, not code mixed into the screens. |
| `history_screen.dart` shows hard-coded `0` for Trips / Accidents, "Last Trip", "Last Trip Date". | The DB must answer 4 cheap queries: trip count, accident count, last trip, last trip date. |
| `emergency_screen.dart` shows "Current Location", "Accident Time", "Call Emergency". | An accident record must hold location + time and be readable by the UI instantly. |
| `settings_screen.dart` only has Dark Mode and Language (Arabic/English). | `AppSettings` must also store `isDarkMode` and `languageCode`, plus the missing settings (countdown, sound, vibration, alert policy). |
| Countdown is **hard-coded 20 s** (`alertSeconds = 20`). Spec says configurable (e.g. 10 s). | Countdown becomes a setting (`countdownSec`) and is copied into each accident (so history is accurate even if the setting changes later). |
| The monitoring screen has a "System Test" button and "Demo Data". | We need `detectionSource = testButton` so test events are never mixed up with real accidents. |
| The model (`assets/models/`) is a **3-class** classifier: Normal / Near Miss / Crash (`cnn_v6_10.tflite` + `rf_v6_10.bin`, 8 sensor channels). GPS is **not** a model input (per the PDF). | The accident record needs `eventClass` (not only "severity"), `confidence`, `modelName`, `modelVersion`. Near Miss events are logged but do not trigger an alert. |
| `MainActivity.kt` is empty and `AndroidManifest.xml` has no permissions/service. `applicationId = com.example.risk_drive` (placeholder). | The native service/outbox contract (section 11) is still open. Change `applicationId` **before** any real user data exists. |
| No Supabase / auth / network code exists yet (re-checked on the 2nd zip: identical to the first). | Cloud layer is new work: doc 06 + SQL in `supabase/migrations/0001_init.sql`. |
| `rf_v6_10.bin` is ~46 MB. | Not my module, but it affects APK size. Tell Islam (AI). |

العربي: المشروع الحالي واجهات فقط. مفيش database ولا native service ولا packages. شاشة السجل بتعرض أصفار ثابتة، والعد التنازلي ثابت على 20 ثانية. الموديل بيطلع 3 classes (Normal / Near Miss / Crash)، وده بيغيّر تصميم جدول الحوادث. لازم الـ DB تبقى مكتبة منفصلة (`lib/data/`) والواجهات تناديها.

---

## 1. The big picture (analogy first)

**Analogy.** Think of an ambulance station.
- The **dispatch radio** (emergency path) must work instantly. Nobody fills in paperwork before sending the ambulance.
- The **filing room** (database) records everything, in parallel and carefully, so nothing is lost and nobody sends two ambulances to the same accident.
- A **sticky note on the dashboard** (native snapshot) holds the phone numbers, in case the filing room is locked.

العربي: تخيّل محطة إسعاف. جهاز اللاسلكي (مسار الطوارئ) لازم يشتغل فورًا ومحدش بيملأ ورق قبل ما يبعت العربية. غرفة الأرشيف (الـ database) بتسجّل كل حاجة بالتوازي وبدقة. وورقة صغيرة على التابلوه (native snapshot) فيها الأرقام لو الأرشيف مقفول.

**Rule that drives everything:** the emergency path never *waits* for the database. The database never *blocks* the alert. But the database must be able to *recover* the truth after any crash.

العربي: القاعدة الأساسية: مسار الطوارئ مبيستناش الـ database، والـ database مش بتعطّل التنبيه، لكن لازم تقدر ترجّع الحقيقة بعد أي crash.

---

## 2. Data inventory — every type of data

| # | Data | Written by | How often | Size | Criticality | Retention |
|---|---|---|---|---|---|---|
| 1 | App settings | UI | rare | ~0.5 KB | High | Permanent |
| 2 | Emergency contacts | UI / Karim | rare | ~0.3 KB each (max 5–10) | **Critical** | Permanent |
| 3 | Trips | Shaimaa/Flutter | 1 start + 1 end + checkpoints every ~30 s or 100 m | ~0.4 KB | Medium | 180 days (trips with an accident are kept) |
| 4 | Accident events (Crash / manual SOS) | AI + Decision Manager | rare | ~0.5 KB | **Critical** | Permanent until user deletes |
| 5 | Near-Miss events (logged only) | AI | maybe many | ~0.4 KB | Low | 90 days, cap 500 |
| 6 | Emergency alerts (1 per contact × channel × kind) | Emergency Manager | per accident | ~0.6 KB | **Critical** | Live with their accident; pending ones never auto-deleted |
| 7 | Meta (schemaVersion, installId, activeTripId, cleanShutdown, cursors) | DB layer | rare | tiny | High | Permanent |
| 8 | Diagnostic log (service started/stopped/died, DB recovered, errors) | all modules | sparse | ~0.2 KB | Low | Ring buffer: 500 entries / 14 days |
| 9 | Debug sensor windows (raw, **off by default**) | debug mode only | only around an accident | ~20–60 KB | Low | Last 20 / 7 days |
| 10 | Native snapshot + native outbox (files, not Hive) | Dart writes snapshot; Kotlin writes outbox | on change / on event | tiny | **Critical** | Snapshot: replaced; outbox: deleted after ingest |

**Cloud copy:** rows 1–6 are also synced to Supabase per user (backup + restore on a new phone). Rows 7–10 are device-only. Details: doc 06.

**Not stored:** continuous raw accelerometer/gyroscope readings, per-second GPS trail, heartbeats (kept in memory / native). Reason: excessive writes, battery, flash wear (requirement #9).

العربي: بنخزّن 10 أنواع بيانات. الأهم: الإعدادات، جهات الاتصال، الحوادث، والـ alerts. مش بنخزّن قراءات الـ sensors الخام ولا GPS كل ثانية ولا heartbeat — عشان البطارية وعدد الـ writes.

---

## 3. Entities & relationships (see `02_ERD.png`)

```
Trip 1 ──< Accident 1 ──< EmergencyAlert >── 1 EmergencyContact (snapshot copy)
AppSettings (singleton)     Meta (key-value)     LogEntry (ring buffer)
```

- A **Trip** has 0..N **Accidents** (`accident.tripId`, nullable: an accident may happen if trip creation failed).
- An **Accident** has 0..N **EmergencyAlerts** (one per contact × channel × kind).
- An **EmergencyAlert** points to a **Contact** by `contactId` but also **copies name + phone** ("snapshot"). Reason: if the contact is edited or deleted later, the history must still show who was alerted.

العربي: Trip فيه 0 أو أكتر Accident، وكل Accident فيه Alerts. الـ Alert بيحتفظ بنسخة من اسم ورقم الشخص وقت الإرسال، عشان لو اتمسح أو اتعدّل بعدين السجل يفضل صح.

---

## 4. Critical review of the proposed schema

| Proposal in the project prompt | Problem | Decision |
|---|---|---|
| `AppSettings.emergencyContacts` | Duplicates `emergencyContactsBox` → two sources of truth. | **Remove.** Contacts live only in `contactsBox`. |
| Separate `pendingAlertsBox` with its own copy of `message`, `accidentId`, `contactId` | Hive has **no cross-box transaction**. Moving an alert between two boxes can crash in the middle → alert in both or in neither → duplicate or lost alert. | **Merge.** A pending alert *is* an `EmergencyAlert` whose `status ∈ {queued, sending, failed-with-nextRetryAt}`. One record, one atomic `put`. The "Pending Alert Storage Mechanism" deliverable = this status machine + `PendingAlertsQueue` class that *queries* `alertsBox` (a few hundred records at most → microseconds). |
| `Accident.alertStatus` | Derived data can drift from the alerts. | Keep as `alertSummary` but only one function (`AccidentRepository.refreshAlertSummary`) may write it, and recovery recomputes it. |
| `Accident.severity` only | The AI model is 3-class, not severity. | Add `eventClass`, `modelName`, `modelVersion`; `severity` is optional (`unknown` by default). |
| `Accident.status` unclear | Needs a real lifecycle (countdown, cancelled, triggered, resolved). | State machine in section 8. |
| DateTime fields | Hive `DateTime` + time zones are error-prone. | Store **epoch milliseconds UTC as `int`**. |
| `phoneNumber` | Format chaos (`012…`, `+2012…`, spaces) → duplicate contacts, SMS failures. | Store `phoneE164` (normalized, e.g. `+201200000000`) + `phoneDisplay`. Unique by `phoneE164`. |
| No units | Speed in km/h vs m/s mistakes. | SI units only: meters, m/s, g, epoch ms. UI converts for display. |
| Trip had no crash-recovery fields | If the app dies mid-trip, `endTime` is never written. | Add `lastLat/lastLng/lastCheckpointAt` (written every ~30 s / 100 m) and `status = interrupted`. |
| Missing | `Meta` (schemaVersion etc.), diagnostic log, `userDisplayName` for the message, `languageCode`/`isDarkMode`, retry settings. | Added. |

العربي: عدّلت المقترح الأصلي في 4 نقاط مهمة: (1) شلت contacts من الـ settings. (2) دمجت pendingAlertsBox جوه alertsBox لأن Hive مفيهوش transactions بين boxes. (3) خليت كل التواريخ epoch ms. (4) رقم الموبايل بيتخزن normalized عشان منع التكرار.

---

## 5. Hive boxes

| Box | Type | Key | Value | Notes |
|---|---|---|---|---|
| `settingsBox` | `Box<AppSettings>` | `'app_settings'` | one object | Singleton. One `put` = atomic. |
| `contactsBox` | `Box<EmergencyContact>` | `contact.id` (UUIDv4) | contact | Unique `phoneE164` enforced in repository. |
| `tripsBox` | `Box<Trip>` | `trip.id` (UUIDv7) | trip | Keys sorted by time → newest-first iteration is cheap. |
| `accidentsBox` | `Box<Accident>` | `accident.id` (UUIDv7) | accident | Includes Near-Miss (`status = loggedOnly`). |
| `alertsBox` | `Box<EmergencyAlert>` | deterministic idempotency key | alert | Also acts as the pending queue. |
| `metaBox` | `Box<dynamic>` | string keys | ints/strings/bools | `schemaVersion`, `installId`, `activeTripId`, … |
| `logBox` | `LazyBox<LogEntry>` | UUIDv7 | log | Lazy: not kept in RAM. Capped. |
| `debugWindowsBox` (optional, off) | `LazyBox<DebugWindow>` | accident id | raw window bytes | Only if `debugLogging` is on. |

**Why `Box` (not `LazyBox`) for the first five:** a normal `Box` loads all values into RAM at open; reads are synchronous and take microseconds. Our data is tiny (< 1 MB total), so this is the fastest choice, and the emergency path can read contacts without `await`.

العربي: الـ Box العادي بيحمّل كل البيانات في الـ RAM وقت الفتح، فالقراءة سريعة جدًا ومن غير await. بياناتنا صغيرة (أقل من 1MB) فده أحسن اختيار. بنستخدم LazyBox بس للـ logs والـ debug لأنها ممكن تكبر.

**Package choice:** use **`hive_ce` + `hive_ce_flutter`** (+ `hive_ce_generator`, `build_runner`), not the old `hive`. As of Nov 2026 `hive_ce` is actively maintained (latest 2.23.x) and the original `hive` is not. Do not pin old versions; use `flutter pub add`.
العربي: استخدم `hive_ce` مش `hive` القديم لأنه متحدّث ومدعوم.

---

## 6. IDs and relationships in Hive

Hive has **no foreign keys, no joins, no auto-increment**. We build them ourselves:

1. **ID = String, generated on the device** (works offline, no server needed).
   - Trip / Accident / Log: **UUIDv7** (time-ordered). Box keys are kept sorted, so iterating `keys` gives chronological order with no extra index. *(OpenCode must verify this with a test.)*
   - Contact: UUIDv4.
   - **Alert: deterministic key** = `"{accidentId}:{contactId}:{channel}:{kind}"`. Putting the same alert twice **overwrites** instead of duplicating. This is the main anti-duplicate trick.
2. **Relationship = storing the other record's ID** (`accident.tripId`). Reading a related record = `box.get(id)`: O(1).
3. **Reverse lookups** (all alerts of an accident, all accidents of a trip): filter `box.values` — fine for hundreds of records. Add an in-memory index (Map) only if a benchmark proves a need.
4. **Referential integrity is enforced in repositories only**: delete accident → delete its alerts (cascade); delete contact → keep old alerts (they hold a snapshot).
5. **Never expose boxes** to the UI or other modules. Only repositories.

العربي: Hive مفيهوش foreign keys. فإحنا بنعمل ID نصي بيتولد على الجهاز (UUID). العلاقة = تخزين الـ ID. وللـ Alert الـ ID بيتحسب من (accidentId + contactId + channel + kind) — فلو حاولنا نكتب نفس الـ alert مرتين بيتكتب فوق نفسه ومش بيتكرر.

---

## 7. Conventions (so all 5 members agree)

| Topic | Rule |
|---|---|
| Time | `int` epoch **milliseconds UTC**. Never local time. |
| Speed | `double` **m/s** (UI shows km/h = m/s × 3.6). |
| Distance | `double` **meters**. |
| Acceleration | `double` **g** (or m/s² — Islam/Shaimaa must state which; field `peakAccelG` assumes g). |
| Coordinates | WGS84 `double` lat/lng; accuracy in meters; nullable if unknown. **Never store `0,0` as "unknown".** |
| Confidence | `double` 0.0–1.0. |
| Enums | Stored by **stable int code**. Append only, never reorder or delete; `unknown = 0` is the safe fallback. |
| Adapters | Generated with `@GenerateAdapters` (hive_ce). Fixed `typeId`s (see 03). Never reuse a field index. |
| Phone | E.164. Egyptian `01x…` → `+201x…`. |

---

## 8. State machines

### Accident status
```
 (AI says Near Miss) ───────────────► loggedOnly (terminal)

 (AI says Crash / SOS) ► detected ► countdown ─┬─ user cancels ─────► cancelled (terminal; false alarm)
                                               ├─ timer ends / immediate policy ─► alertTriggered ─┬─► resolved (user says "I'm OK")
                                               │                                                   └─► (stays alertTriggered)
                                               └─ app died, too old to alert ─► expired (terminal)
```
Allowed transitions are checked in code. `alertTriggered` can be entered **once** (compare-and-set) → this is the first lock against duplicate alerts.

### Alert status
```
queued ─► sending ─┬─► sentToCarrier ─► delivered
                   ├─► failed ─(retryCount < max)─► queued (nextRetryAt set)
                   │          └─(retries exhausted / too old)─► abandoned
queued/sending/failed ─(accident cancelled)─► cancelled
```
`sentToCarrier` = the phone handed the SMS to the network (not delivered yet). `delivered` only if a delivery report arrives. We never promise more than this.

العربي: لكل Accident و Alert دورة حياة (state machine) واضحة. الانتقال إلى `alertTriggered` يحصل مرة واحدة فقط — ده أول قفل ضد التكرار. و`sentToCarrier` معناها الموبايل سلّم الرسالة للشبكة، مش إنها وصلت.

---

## 9. Pending alerts and the retry policy

**Flow**
1. Alert triggers → repository creates one `EmergencyAlert` per active contact (ordered by `priority`) with `status = queued` using deterministic keys.
2. The sender calls `claimForSending(id)`: inside one serialized step it checks `status ∈ {queued, failed-and-due}` then sets `sending` + `lastAttemptAt`. Only **one** caller can win.
3. Result arrives: `markSent` / `markFailed(errorCode)` (retryCount+1, `nextRetryAt`) / `markDelivered`.
4. `PendingAlertsQueue.due(now)` returns alerts that need work. On app/service start it is the **first** thing recovery runs.

**Retry policy (defaults, configurable):** exponential backoff with jitter: 10 s → 20 s → 40 s → 80 s → 160 s, capped at 5 min; up to 8 attempts **and** at most 60 minutes after creation; then `abandoned` and the UI shows a red "not delivered" state. Retry only the failed contacts, never all of them.

**Uncertain `sending` after a crash.** If the process dies while `sending`, we do not know if the SMS left the phone. For an emergency we choose **at-least-once**: on recovery, resend once, and the message always contains a short reference code (e.g. `#A1B2`) so the receiver recognises a duplicate. Mark `errorCode = 'RESENT_AFTER_CRASH'`.

العربي: الـ Alert المعلّق هو نفسه سجل الـ Alert بحالة queued/failed. مفيش صندوق تاني. المحاولات بتزيد تدريجيًا (10 ثانية ثم 20 ثم 40…) لحد 8 محاولات أو ساعة. لو التطبيق وقع أثناء الإرسال، بنعيد الإرسال مرة واحدة (أحسن رسالتين من ولا رسالة)، والرسالة فيها كود مرجعي علشان المستلم يعرف إنها نفس الحادث.

---

## 10. How we avoid data loss and duplicate alerts

**Duplicate prevention — 6 layers**
1. Deterministic alert key (overwrite, not insert).
2. `claimForSending` — only one sender wins (serialized).
3. Accident `countdown → alertTriggered` allowed once.
4. **Cooldown:** a new detection within 60 s on the same trip is merged into the open accident (`repeatCount++`) — crashes produce several impacts.
5. Reference code in every message.
6. Cancellation/update messages are separate alerts (`kind = cancellation`), also deterministic.

**Data-loss prevention**
1. **Fire both, await neither:** the emergency path starts the DB write and the SMS at the same moment; it never waits for Hive.
2. **Serial write queue** inside every repository: one write at a time, in order (also prevents two read-modify-write races; `await put` is not atomic with a preceding `get`).
3. **Native outbox** (section 11): if Hive fails or the app is dead, Kotlin still records what it did.
4. **Corruption handling:** if a box fails to open → rename files to `*.corrupt-<time>`, open an empty box, rebuild contacts/settings from the native snapshot, log it. The app must still start.
5. **Single writer:** only repositories write; no screen touches a box.
6. **Backup before migration** (section 14).
7. `android:allowBackup="false"` (or exclude Hive files) so Android Auto-Backup never restores a half-written database onto another phone.

العربي: 6 طبقات ضد التكرار و7 ضد فقدان البيانات. أهم نقطتين: (1) مسار الطوارئ يبدأ الكتابة والإرسال في نفس اللحظة ومايستناش الـ DB. (2) كل repository عنده طابور كتابة واحد ورا الآخر، لأن `get` ثم `await put` مش atomic.

---

## 11. The big open problem: Hive vs the Android foreground service  ⚠️ decision needed

Hive is not safe to open from two isolates/processes at once. The requirement says emergency processing must not depend on the Flutter UI, so the detection/alert code may run when Flutter is not alive. Two options:

| | Option A — Native emergency path (**recommended**) | Option B — Everything in Dart (background isolate) |
|---|---|---|
| Who sends the SMS | Kotlin service (`SmsManager`) | Dart in a background isolate |
| How it gets contacts/settings | Reads `emergency_snapshot.json` (written by Dart after every contact/settings change, atomic: write temp file → rename) | Reads Hive via `IsolatedHive` (hive_ce) |
| How results reach the DB | Kotlin appends lines to `native_outbox.jsonl`; Dart ingests it at startup / when UI opens, then truncates it | Direct writes |
| Pros | Works even if Flutter engine is dead or Hive is corrupt; battery-friendly; survives reboot | One language; simpler data flow |
| Cons | Two small formats to keep in sync (contract in doc 04) | Flutter engine must stay alive in background; Hive corruption blocks the alert |

I recommend **A** because requirement #4 ("database failures must not prevent emergency communication"). It must be agreed with **Shaimaa** (service) and **Karim** (sender). The file formats are specified in `04_INTEGRATION_CONTRACTS.md`.

العربي: Hive مش آمن لو اتفتح من أكتر من isolate. عشان كده بنقترح الخيار A: الـ Kotlin service يقرا ملف JSON صغير (snapshot) فيه الأرقام والإعدادات، ويكتب نتيجة الإرسال في ملف outbox، والـ Dart يستورده بعدين. كده التنبيه يشتغل حتى لو Hive بايظ. لازم نتفق عليه مع شيماء وكريم.

---

## 12. Retention & cleanup

| Data | Rule |
|---|---|
| Settings, Contacts, Meta | Permanent |
| Crash / manual SOS accidents + their alerts | Permanent until the user deletes; user can "Clear history" |
| Cancelled (false alarm) accidents | 365 days (useful to improve the model) |
| Near-Miss (`loggedOnly`) | 90 days, max 500 |
| Trips without accident | 180 days; trips with an accident are pinned |
| Alerts with status `queued/sending/failed(retry)` | **Never deleted** until terminal |
| Log entries | 500 entries / 14 days |
| Debug windows | 20 / 7 days |

Retention cleanup is **local only** — it never deletes from the cloud (only an explicit user delete does, via `deletedAt`).

Cleanup runs: after the first UI frame on app start, and after a trip ends. **Never** while an accident is in `countdown`/`alertTriggered` with pending alerts. Use one `deleteAll(keys)` per box, then `compact()` if many deletes.

العربي: الحوادث الحقيقية بتفضل دايمًا. الرحلات العادية 180 يوم. الـ Near Miss 90 يوم. السجلات 14 يوم. التنظيف بيشتغل بعد ما الواجهة تظهر، ومش أثناء حادث نشط.

---

## 13. Hive performance rules

1. Open only the critical boxes before `runApp` (settings, contacts, alerts, accidents, meta) in parallel with `Future.wait`; open trips/log after the first frame.
2. Plain `Box` for small data (sync reads); `LazyBox` only for logs/debug.
3. Batch with `putAll` / `deleteAll`; never write per sensor window or per second.
4. Trip checkpoint every ~30 s or ~100 m only, not per GPS fix.
5. Keep objects small; no big strings or lists inside records; store enums as ints.
6. Compaction: custom `compactionStrategy` (compact when deleted entries > ~20) plus manual `compact()` after cleanup.
7. Measure, don't guess: benchmark harness in doc 05 (target: write < 100 ms, p95, on a low-end real device).
8. No encryption in phase 1 (Keystore failure could block opening boxes, which violates requirement #4). Revisit later with a fallback.

العربي: افتح الـ boxes المهمة بس قبل `runApp`. استخدم batch writes. ماتكتبش مع كل قراءة sensor. وقيس الأداء على جهاز حقيقي.

---

## 14. Startup, recovery and migration

**Startup sequence (`AppDatabase.init()` and the same logic in recovery):**
1. `Hive.initFlutter()` → register adapters.
2. Open critical boxes (with corruption handling).
3. Read `schemaVersion` → run `MigrationRunner` (backup first; sequential `v1→v2→…`; failure = keep backup, continue in safe mode).
4. **Ingest native outbox** → apply to `alertsBox`/`accidentsBox`.
5. **Recover interrupted work:**
   - Trips `active` with no live service → `interrupted`, `endedAt = lastCheckpointAt`.
   - Accidents in `countdown` whose time is over (the app died mid-countdown): **fail-safe → trigger the alert** if age < 10 min, otherwise `expired`. ⚠️ *Product decision to confirm with the team.*
   - Alerts `queued/sending/failed` → give to the retry scheduler.
6. Refresh `alertSummary` for affected accidents.
7. Schedule cleanup after the first frame.
8. Write `cleanShutdown = false`; set `true` on a clean stop → tells us whether last exit was a crash.

**Device reboot:** Shaimaa's `BOOT_COMPLETED` receiver restarts the service; step 4–5 run again.

**Migration rules:** append-only fields with new indexes, nullable or defaulted; never rename/reuse indexes; each migration is a small idempotent function with its own test; keep a backup copy of `.hive` files until the next successful start.

العربي: عند التشغيل بنفتح الـ boxes، نعمل migration لو لازم، نستورد outbox، ونصلّح اللي اتقطع (رحلات متوقفة، عد تنازلي انتهى، alerts معلّقة). قرار مهم محتاج موافقة الفريق: لو التطبيق وقع أثناء العد التنازلي، نبعت التنبيه احتياطًا (لو أقل من 10 دقايق).

---

## 15. Privacy

Phone numbers and locations are personal data. They stay on the device (no cloud). Do not log phone numbers or coordinates in plain debug output. Provide "Clear all data". Google Play: automatic SMS and background location are restricted permissions that need a declaration; this affects Karim/Shaimaa, but the DB stores only what is needed.

---

## 16. Open decisions to confirm with the team

| # | Decision | My default |
|---|---|---|
| 1 | Native emergency path (A) vs Dart-only (B) | **A** |
| 2 | Does a Near-Miss create a record? | Yes, `loggedOnly`, no alert |
| 3 | App died mid-countdown: alert or not? | Alert if age < 10 min |
| 4 | Default countdown | 10 s (range 5–30) |
| 5 | Immediate-alert threshold (crash confidence) | 0.90, policy off by default |
| 6 | Number of contacts | max 5 active |
| 7 | Units of acceleration from the sensor module | g |
| 8 | Change `applicationId` from `com.example.risk_drive` | Yes, now |
| 9 | Cancellation SMS after an alert was already sent | Yes (`sendCancellationUpdate = true`) |

---

## 17. Cloud account and sync (Supabase) — summary
Users sign up / log in (internet needed only for that and for sync). Hive stays the source of truth; Supabase holds a per-user copy protected by Row Level Security so a user who changes phone can log in and restore everything. The emergency path never calls Supabase. Every synced record gets `updatedAt` + `deletedAt`; sync is push (dirty rows, idempotent upsert) + pull (server cursor), last-write-wins. Restored data is history only: pending alerts become `abandoned`, countdown accidents `expired`, so an old alert is never sent from a new phone. Full design: `06_SUPABASE_CLOUD_SYNC.md`; manual setup: `07_SUPABASE_SETUP_GUIDE.md`.
العربي: Supabase بيحفظ نسخة من بيانات كل مستخدم عشان لو غيّر الموبايل يسجل دخول ويرجّع كل حاجة. Hive يفضل هو المرجع، ومسار الطوارئ مابيكلمش Supabase أبدًا، والبيانات المسترجعة تاريخ بس مش بتتبعت تاني.

## Step-1 checkpoint (answer before we move on)
1. Do you agree that `pendingAlertsBox` becomes a status inside `alertsBox`? Why is that safer in Hive?
2. Why is the alert key deterministic?
3. Why does the SMS path never `await` the database?
4. Why must restored alerts from the cloud never be re-sent on a new phone?

العربي: قبل ما نكمّل جاوب: (1) ليه دمجنا pendingAlertsBox؟ (2) ليه الـ key للـ alert ثابت ومحسوب؟ (3) ليه الإرسال مابيستناش الـ DB؟ (4) ليه الـ alerts المسترجعة من السحابة مش بتتبعت تاني على الموبايل الجديد؟
