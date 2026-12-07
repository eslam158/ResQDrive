# ResQDrive

**Offline AI-Based Accident Detection Mobile Application**

ResQDrive is a Flutter mobile application that detects potential road accidents using on-device machine learning and smartphone sensors. It runs crash inference locally on Android, can keep monitoring through a foreground service, and provides a local emergency-assistance flow for alerting trusted contacts.

Arabic overview: `README_AR.md`

## Key Features

- Offline accident detection using on-device TensorFlow Lite model assets.
- Accelerometer/gyroscope/barometer sensor analysis.
- Crash, near-miss, and normal-driving classification (rules + ML classifier).
- Android foreground monitoring service with a local crash alarm (flash + spoken warning).
- Emergency countdown with clear user confirmation and cancellation.
- Best-effort GPS location capture with timeout and last-known fallback.
- Emergency contacts with validation and Egyptian/international phone normalization.
- Durable local alert records with retry/backoff, idempotency, and restart recovery.
- Manual SMS composer handoff and a manual ambulance dialer action (123).
- Local Hive persistence with optional Supabase auth/cloud sync.
- English/Arabic UI with emergency accessibility improvements.

## Technologies

- **App:** Flutter / Dart (SDK `>=3.0.0 <4.0.0`)
- **Local storage:** Hive CE
- **Location:** `geolocator`
- **Launching SMS/dialer/maps:** `url_launcher`
- **Connectivity:** `connectivity_plus`
- **Backend (optional):** Supabase (`supabase_flutter`)
- **Native:** Android Kotlin, foreground service, TensorFlow Lite interpreter
- **AI assets:** `assets/models/` (`cnn_v6_10.tflite`, Random Forest feature/model files)
- **Sensors:** accelerometer, gyroscope, barometer; activity recognition via Google Play services

Model training tooling is not included in this repository; the app consumes the bundled model assets.

## Project Status

Under development. Core accident detection and the local emergency flow are implemented. Remote messaging integrations, native crash-event replay/ACK, and real-device validation remain incomplete or unverified (see [Implemented vs. Not Implemented](#implemented-vs-not-implemented)).

## Platform Support

- **Android:** primary target. Native monitoring, permissions, foreground service, crash alarm, and the Flutter↔Kotlin bridge are Android-only.
- **iOS / web / desktop:** the Flutter UI can run, but `NativeBridge` reports unsupported and the app operates without native crash monitoring.

## Project Structure

```text
lib/
  main.dart                 App shell, startup, emergency/native wiring
  screens/                  Home, monitoring, emergency, history, settings, accident alert
  features/                 Auth, contacts, settings, sync, system test
  emergency/                EmergencyController, location, message builder, SMS/call launcher, coordination
  data/                     Hive database, models/adapters, repositories, recovery/outbox services
  services/                 NativeBridge (MethodChannel/EventChannel)
  widgets/                  Shared UI widgets
android/app/src/main/kotlin/com/example/risk_drive/
                            MonitoringService/Controller, crash detection, alarm, TFLite, sensors
assets/models/              Bundled on-device model assets
supabase/                   SQL migrations and delete-account Edge Function
docs/                       Architecture, data model, integration, testing and Supabase guides
test/                       Unit and widget tests
```

## Emergency System

### Emergency flow and user confirmation

1. A crash event arrives from the native Android monitoring service via `NativeBridge` (`resqdrive/events`), or a simulated System Test is started from the UI.
2. `EmergencyController` validates and serializes the action, suppresses duplicate events, and records an `Accident` in Hive (`detected` → `countdown` or `alertTriggered`).
3. The countdown is settings-driven and clamped; a high-confidence policy can trigger immediately.
4. The user can cancel (“I am OK”) or confirm help. Destructive/irreversible actions use explicit confirmation dialogs and busy guards to prevent double actions.
5. The app builds an AR/EN emergency message and creates one alert record per selected contact, with a frozen recipient snapshot.
6. The real SMS is handed to the user through the system SMS composer (`sms:` URI). **ResQDrive does not send SMS automatically and does not request `SEND_SMS`.**
7. The composer handoff is recorded as `composerOpened` (waiting for the user). `sentToCarrier` and `delivered` are not claimed unless separately evidenced.

### GPS location handling and fallback

`LocationService` captures emergency location best-effort:

- Timeout-bounded fresh GPS fix.
- Optional last-known location fallback, clearly labeled as not fresh.
- Explicit unavailable states for permission denied, permanently denied, location services disabled, timeout, invalid fix, and errors.
- Rejection of invalid coordinates (including `0,0`), poor accuracy, and stale fixes.
- Location failure never blocks the emergency countdown or alert-record creation; the message states when location is unavailable.
- The emergency message includes a maps link only for valid coordinates.

### Emergency contacts and phone normalization

- Contacts are managed from the contacts screen with add, edit, delete, reorder, and active/inactive toggles.
- Validation: non-empty name (max 60 characters), valid phone, duplicate-phone rejection, at most five active contacts, soft delete.
- `PhoneNormalizer` supports conservative E.164 international numbers and preserves Egyptian formats: local `0...`, `+20...`, `0020...`, and Arabic-Indic digits.
- Consent fields exist in the contact model (`pending`, `confirmed`, `withdrawn`, `unreachable`); new contacts default to `pending`. **A dedicated recipient-consent onboarding/opt-out UI is not implemented and consent is not yet enforced by the send path.**
- Contacts are entered manually; there is no device contact picker or contacts permission.

### Local alert persistence, retry, and recovery

- Alert records are durable Hive records with recipient snapshots, message text, status, retry count, next-retry time, and error details.
- Alert IDs are deterministic, so creating the same initial alerts is idempotent.
- `claimForSending` ensures only one send attempt can claim an alert at a time.
- Failed composer attempts apply backoff and can become `abandoned` after retry limits.
- `recoverSending()` and `RecoveryService` handle alerts/accidents interrupted by a crash or restart.
- Recovery may create queued alert records for recovered incidents; it does not auto-open the SMS composer. A fresh-confirmation policy for recovery-created records remains an open product decision.

### Alert status meanings

| Status | Meaning |
|---|---|
| `queued` | Alert record created; no composer handoff yet. |
| `sending` | Transient claim before opening the composer. |
| `composerOpened` | SMS composer opened by the OS; the user may edit, cancel, or not send. Not proof of sending. |
| `sentToCarrier` | Send evidence only where explicitly supported; not claimed by the normal composer flow. |
| `delivered` | Delivery evidence only; not claimed by the normal composer flow. |
| `failed` | Composer/open attempt failed. |
| `cancelled` | Alert cancelled before sending. |
| `abandoned` | No longer actionable after recovery/retry policy. |

### Manual emergency call launcher

- The emergency screen offers **Call ambulance 123** behind a confirmation dialog.
- It uses a `tel:123` intent to open the device dialer via `url_launcher`.
- The app explicitly states that the call is **not** placed automatically and does **not** detect call initiation or completion.
- The real dialer behavior has not been verified on a physical device in this repository state.

### Accessibility and emergency UI

- Visible phase/status banners, including no-contact and unavailable-location conditions.
- Busy-state feedback and disabled actions while an emergency action is in flight.
- Confirmation dialogs with clear cancel paths for confirm-help, mark-safe, and ambulance-dialer actions.
- Semantics and live-region labels for the phase header, countdown, contacts, and alerts.
- Minimum 48 px touch targets and a vertical, one-handed action layout.
- Explicit status labels distinguish queued, composer opened, sent to carrier, delivered, failed, cancelled, and abandoned.
- TalkBack traversal and small-screen/locked-screen behavior have not been verified on a real device.

## Implemented vs. Not Implemented

### Implemented

- On-device crash detection and native monitoring service.
- Emergency countdown, cancel/confirm/complete actions, and duplicate suppression.
- GPS capture with timeout, validity/staleness checks, and last-known fallback.
- AR/EN emergency message builder with sanitization and SMS segment estimation.
- Local durable alert records, recipient snapshots, retry/backoff, idempotency, and restart recovery.
- SMS composer handoff and manual ambulance dialer handoff.
- Emergency contact management and Egyptian/international phone normalization.
- Emergency screen confirmations, busy guards, status labels, and accessibility semantics.
- Optional Supabase auth/sync and SQL migrations.

### Not implemented / externally dependent / not verified

- **Automatic SMS sending:** not implemented; no `SEND_SMS` permission.
- **SMS sent/delivered tracking:** not provided by the composer flow.
- **WhatsApp integration:** not implemented. No Meta Cloud API client, templates, webhook handler, or messaging backend exists.
- **Dynamic multi-channel coordinator:** a tested skeleton exists under `lib/emergency/coordination/`, but it is not wired into the live emergency flow.
- **Native crash-event durability:** no stable native incident/event ID, no native durable outbox producer, no replay, and no Dart→native ACK. Live EventChannel events can be missed if Flutter is detached.
- **Boot recovery:** no `RECEIVE_BOOT_COMPLETED` permission and no boot receiver.
- **Recipient consent UI/enforcement:** consent fields exist, but there is no consent onboarding/opt-out screen and the send path does not enforce consent status.
- **Android build and real-device verification:** not performed in the current documented verification pass.
- **Background/locked-screen/OEM/Android 13–15 behavior, TalkBack, real SMS/call behavior:** not verified.

## Permissions

Declared in `android/app/src/main/AndroidManifest.xml`:

- `INTERNET`
- `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`
- `ACCESS_BACKGROUND_LOCATION` (declared but **not requested** by the current runtime flow)
- `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`
- `POST_NOTIFICATIONS`
- `WAKE_LOCK`
- `ACTIVITY_RECOGNITION` and Google Play services activity recognition

Runtime requests in `MainActivity` cover fine/coarse location, activity recognition (API 29+), and notifications (API 33+).

**Not declared:** `SEND_SMS`, `RECEIVE_BOOT_COMPLETED`, exact-alarm, or full-screen-intent permissions.

## Backend (Supabase, Optional)

The phone's Hive database is the source of truth. Supabase is an optional per-user backup/auth/sync backend.

- Migrations: `supabase/migrations/`
- Edge Function: `supabase/functions/delete-account/`
- Setup guide: `supabase/README.md` and `docs/07_SUPABASE_SETUP_GUIDE.md`
- Sync rules: `docs/06_SUPABASE_CLOUD_SYNC.md`

Never commit real credentials. The app reads the public project URL and anon key from Dart defines loaded from `env.json`; the service-role key must never be placed in the app or repository.

## Setup

### Prerequisites

- Flutter SDK with Dart `>=3.0.0 <4.0.0`.
- Android Studio / Android SDK and an Android device or emulator.
- Internet access for the initial dependency download.

### 1. Install dependencies

```bash
flutter pub get
```

### 2. (Optional) Configure Supabase

The app starts without Supabase configuration using local/unavailable auth. To enable Supabase auth/sync:

1. Copy the template:

   ```bash
   # PowerShell
   Copy-Item env.example.json env.json
   ```

2. Fill in your public project values:

   ```json
   {
     "SUPABASE_URL": "https://YOUR-PROJECT-REF.supabase.co",
     "SUPABASE_ANON_KEY": "YOUR-ANON-PUBLIC-KEY"
   }
   ```

3. Run the app with the env file:

   ```bash
   flutter run --dart-define-from-file=env.json
   ```

`env.json` is git-ignored. Follow `supabase/README.md` to apply migrations and deploy the `delete-account` function.

### 3. Run the app

```bash
# Desk testing: sensors always available, no speed gate
flutter run

# Real driving: enable the native speed gate
flutter run --dart-define=RESQ_SPEED_GATE=true
```

The native crash detector uses bundled model assets from `assets/models/`, declared in `pubspec.yaml`.

### 4. Regenerate Hive adapters (only if models change)

```bash
dart run build_runner build --delete-conflicting-outputs
```

## Testing

Full suite:

```bash
flutter analyze
flutter test
```

Focused emergency suites:

```bash
flutter test test/emergency/location_and_message_test.dart test/emergency/recovery_persistence_test.dart test/emergency/emergency_coordinator_test.dart test/emergency/emergency_call_launcher_test.dart test/features/emergency_controller_test.dart test/features/system_test_flow_test.dart test/features/emergency_contacts_screen_test.dart
```

Current local verification (2026-12-07): `flutter analyze` reports no issues and `flutter test` passes 145 tests. Android builds, instrumentation tests, and real-device behavior were not verified.

## Security and Privacy

- No `SEND_SMS` permission and no automatic messaging.
- No WhatsApp/Meta or other provider credentials or endpoints are present.
- Public Supabase URL/anon key are supplied through git-ignored `env.json`; the service-role key is restricted to the server-side Edge Function.
- Emergency logs avoid raw coordinates, phone numbers, and full message bodies in the reviewed emergency code.
- Contacts are stored locally in Hive; no contacts or call-log permission is used.
- The manifest declares `ACCESS_BACKGROUND_LOCATION` but the current runtime flow does not request it; this policy/consent mismatch remains to be resolved.

## Known Limitations

- No automatic SMS send and no carrier delivery confirmation.
- No WhatsApp or other remote messaging provider.
- No native crash-event replay/ACK or stable native incident ID; process death can lose a live event.
- No boot recovery.
- Dynamic channel coordination is a skeleton, not part of the live flow.
- Recipient consent is modeled but not collected or enforced in the UI/send path.
- Recovery can create queued alert records without a fresh confirmation gate.
- No real-device verification for GPS, permissions, background/OEM behavior, SMS composer, dialer, or accessibility.
- The in-memory countdown UI is not resumed as a live timer after process death; durable state is recovered on restart.

## Documentation

- `IMPLEMENTATION_REPORT.md` — consolidated implementation and verification report.
- `updata.txt` — chronological project/implementation log.
- `docs/` — database, data-model, integration, testing, and Supabase guides.
- `supabase/README.md` — backend setup.
