<div align="center">

# ResQDrive

**Offline AI crash detection that calls for help when you can't.**

![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)
![Kotlin](https://img.shields.io/badge/Kotlin-7F52FF?logo=kotlin&logoColor=white)
![LiteRT](https://img.shields.io/badge/LiteRT%20(TFLite)-FF6F00?logo=tensorflow&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-3ECF8E?logo=supabase&logoColor=white)

Graduation project · DEPI · Cairo, 2026

[**Defense slides (PDF)**](docs/presentation/ResQDrive-defense.pdf) · [PPTX](docs/presentation/ResQDrive-defense.pptx) · [Arabic README](README_AR.md)

<img src="docs/screenshots/02-home.webp" alt="ResQDrive home screen, monitoring stopped and active" width="100%">

</div>

ResQDrive is an Android app (Flutter UI + native Kotlin service) that detects a possible road accident **on the phone itself, with no internet connection**. It reads the motion sensors in a foreground service, decides with a rule engine, classifies the impact with an on-device LiteRT (TensorFlow Lite) model, and starts a countdown. If the driver does not answer "I'm OK", ResQDrive alerts the emergency contacts with the location and can place a call to 123.

## Screenshots

<img src="docs/screenshots/01-onboarding.webp" alt="Sign in, sign up and account screens" width="100%">

*Sign up once. Detection and the emergency flow keep working offline.*

<img src="docs/screenshots/02-home.webp" alt="Home screen" width="100%">

*One tap starts monitoring. Live speed and GPS status on the home screen.*

<img src="docs/screenshots/03-monitoring.webp" alt="Monitoring screen with permissions and sensor status, and the persistent notification" width="100%">

*Permissions at a glance (tap one to enable it), live sensor status, and the persistent protection notification.*

<img src="docs/screenshots/04-emergency.webp" alt="Emergency screen and crash countdown" width="100%">

*A 10-second countdown to say "I'm OK". Otherwise the emergency contacts are alerted.*

<img src="docs/screenshots/05-settings.webp" alt="Settings screens" width="100%">

*Light and dark themes, Arabic and English, alert options, and up to 5 emergency contacts.*

## How it works

```mermaid
flowchart LR
  S["Accelerometer, gyroscope, rotation vector<br/>100 Hz, foreground service"] --> W["Resampled window<br/>1600 x 9, 16 s"]
  W --> R{"Rules<br/>impact + stillness"}
  W --> M["LiteRT CNN<br/>CRASH / NEAR_MISS / NORMAL"]
  R -->|crash event| C["Countdown<br/>10 s default"]
  M -.->|verdict reported| C
  C -->|I am OK| X["Cancelled<br/>nothing is sent"]
  C -->|expires| H["SMS with coordinates<br/>+ optional call to 123"]
```

The **rules own the alert**. The model reports its verdict with the event, but it does not fire the alert on its own (`MODEL_DRIVES_ALERT = false`) until it has been validated on real driving data.

## Key features

**Detection (all on-device)**
- Accelerometer, gyroscope and rotation vector at 100 Hz, converted to an earth-aligned frame so the phone can sit in any orientation. Barometer at 5 Hz, used only for a pressure change, never as a model input.
- Rule engine plus a CNN (`cnn_v6_10.tflite`) that classifies the last 16 seconds as `CRASH`, `NEAR_MISS` or `NORMAL`.
- Battery-aware gates: sensors start when Google Activity Recognition reports `IN_VEHICLE` or the speed passes 25 km/h, and stop below 10 km/h.

**Background monitoring**
- Foreground service (type `location`) with a persistent notification and a wake lock while the sensors run.
- Restarts after a reboot or an app update if monitoring was on and "Allow all the time" location is granted.
- On impact the phone blinks its flash and speaks a warning.
- When the Flutter UI is not running, `NativeEmergency` runs the countdown, the SMS and the call natively. A notification button cancels it ("I'm OK"). Events are written to a native outbox and ingested by the app the next time it opens.

**Emergency response**
- Countdown of 10 s by default (adjustable from 5 to 30), with a full-screen "I'm OK" action.
- Best-effort GPS: fresh fix bounded to 5 s by default, a labelled last-known fallback, and rejection of `0,0`, poor-accuracy and stale fixes. A missing fix never blocks the alert.
- Bilingual (Arabic / English) message with the name, a reference code, time, written-out coordinates and a Google Maps link, trimmed to fit two SMS segments.
- SMS is sent in the background when `SEND_SMS` is granted. Without it nothing is sent automatically: the alerts stay queued, the screen asks the user to allow SMS, and each alert has an "Open SMS composer" button for a manual send.
- Optional automatic call to 123 (off by default, needs `CALL_PHONE`) and a manual "Call ambulance 123" button that opens the dialer after a confirmation.
- Up to 5 active emergency contacts with validation and Egyptian / international phone normalization.

**Data and reliability**
- Everything is stored locally in Hive CE: accidents, alerts, contacts, settings, trips and logs. The phone is the source of truth.
- Durable alert records with deterministic IDs (no duplicates), one-sender-at-a-time claims, retry with backoff, and recovery after a restart.
- Honest alert states: `queued`, `sending`, `composerOpened`, `sentToCarrier`, `failed`, `cancelled`, `abandoned`. The app never claims `delivered`, because the carrier flow does not report it.
- Account and optional cloud backup with Supabase (email auth, row-level security, and an Edge Function for account deletion).

**UI**
- Arabic-first UI with English, dark and light themes, one font (IBM Plex Sans Arabic), 48 px touch targets and screen-reader labels on the countdown and alert states.

## Detection details

| Parameter | Value |
|---|---|
| Sensor rate | 100 Hz (accelerometer, gyroscope, rotation vector). Barometer 5 Hz |
| Window | Ring buffer resampled by zero-order hold into `float32 [1, 1600, 9]` (16 s). The buffer resets on a gap longer than 1 s |
| Channels | ax, ay, az, gx, gy, gz, \|acc\|, \|gyro\|, validity mask. Units: g and deg/s. No normalization |
| Impact rule | Earth-aligned horizontal acceleration above 25 m/s² |
| Outcome check | 4 s after impact. The first 1.8 s is ignored as settling, then the phone must be still: mean gyro below 1.2 rad/s and mean acceleration deviation below 2.0 m/s² |
| Cooldown | 7 s, so one crash is not counted twice |
| Model | `cnn_v6_10.tflite`, output `float32 [1, 3]`, two threads. Classified after the impact when the buffer holds a full 16 s window. An earlier impact is covered by the rules alone |
| Speed gate | Default **on**. `--dart-define=RESQ_SPEED_GATE=false` keeps the sensors always on, for desk testing |

## Emergency timeline

| Time | Step |
|---|---|
| 0:00 | Impact. The crash event reaches Flutter and an accident record is written |
| +0:04 | Stillness check (first 1.8 s ignored as settling) |
| 0:04 | Countdown starts (10 s by default). "I'm OK" cancels, and nothing leaves the phone |
| 0:14 | One message per contact, up to five, with the coordinates |
| 0:15 | If the switch is on and `CALL_PHONE` is granted, a real call to 123 is placed |

## Permissions

| Permission | Why | Requested |
|---|---|---|
| `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION` | Speed and the crash location | Runtime |
| `ACCESS_BACKGROUND_LOCATION` | Keeps monitoring working when the app is closed and after a reboot ("Allow all the time") | Runtime, second step |
| `ACTIVITY_RECOGNITION` | Detects `IN_VEHICLE` to save battery | Runtime |
| `POST_NOTIFICATIONS` (API 33+) | Persistent notification and the crash notification | Runtime |
| `SEND_SMS` | Background alert SMS. Without it the alerts stay queued and can be sent manually from the SMS composer | Runtime |
| `CALL_PHONE` | Optional automatic call to 123 | Runtime |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION` | The monitoring service | Manifest |
| `WAKE_LOCK` | Keeps the CPU awake while the sensors run | Manifest |
| `RECEIVE_BOOT_COMPLETED` | Restarts monitoring after a reboot or update | Manifest |
| `INTERNET` | Sign-in and optional sync | Manifest |

The **Monitoring** screen shows the state of the five user-facing permissions (location, location all the time, activity recognition, notifications, calls) and lets you enable a missing one with one tap. There is no contacts or call-log permission. Contacts are typed in manually.

## Architecture

```mermaid
flowchart TB
  subgraph Flutter["Flutter / Dart"]
    UI["Screens, theme, navigation"]
    EC["EmergencyController<br/>countdown, contacts, alerts"]
    DB[("Hive CE<br/>local source of truth")]
  end
  subgraph Android["Android / Kotlin"]
    MS["MonitoringService<br/>sensors, rules, LiteRT, alarm"]
    NE["NativeEmergency<br/>works with no UI"]
    SMS["SmsSender, PhoneCaller,<br/>BootReceiver"]
  end
  UI --> EC --> DB
  EC <-->|"MethodChannel resqdrive/control<br/>EventChannel resqdrive/events"| MS
  MS --> NE --> SMS
  DB -.->|optional sync| SB[("Supabase")]
```

```text
lib/
  main.dart                 App shell, startup, emergency/native wiring
  screens/                  Home, monitoring, emergency, settings, accident alert
  features/                 auth, contacts, settings, sync, system test
  emergency/                EmergencyController, location, message builder, SMS/call, coordination
  data/                     Hive database, models, repositories, recovery and native-outbox services
  services/                 NativeBridge (MethodChannel / EventChannel)
  theme/ widgets/           Design system and shared widgets
android/app/src/main/kotlin/com/example/risk_drive/
  service/                  MonitoringService, MonitoringHost, BootReceiver
  sensor/ math/ ml/         SensorHub, coordinate transform, window buffer, CrashClassifier
  detector/                 CrashDetector (rules + post-impact stillness check)
  activity/ location/       Activity Recognition, speed tracker
  alarm/ emergency/ sms/ call/   Crash alarm, NativeEmergency, SmsSender, PhoneCaller
  bridge/                   EventBus (buffers events while the UI is detached)
supabase/                   SQL migrations and the delete-account Edge Function
docs/                       Presentation, screenshots and guides
```

## Tech stack

Flutter / Dart · Kotlin (Java 17) · LiteRT 1.4.0 (TensorFlow Lite runtime) · Google Play services (activity recognition, location) · Hive CE · `geolocator` · `url_launcher` · `connectivity_plus` · Supabase (`supabase_flutter`) · IBM Plex Sans Arabic (SIL OFL).

Model training code is not part of this repository. The app consumes the trained `.tflite` asset.

## Getting started

**Prerequisites:** Flutter SDK (Dart `>=3.0.0 <4.0.0`), Android Studio with the Android SDK, JDK 17, and a **real Android device** (the sensors are not available on most emulators).

```bash
flutter pub get
```

### Configure Supabase (required for the first sign-in)

The first launch shows the sign-in screen, and an account is created online once. Without a Supabase configuration the sign-in is unavailable, so configure it before running:

```bash
# PowerShell
Copy-Item env.example.json env.json
```

```json
{
  "SUPABASE_URL": "https://YOUR-PROJECT-REF.supabase.co",
  "SUPABASE_ANON_KEY": "YOUR-ANON-PUBLIC-KEY"
}
```

`env.json` is git-ignored. Use only the public anon key in the app, and never the service-role key. See [`supabase/README.md`](supabase/README.md) to apply the migrations and deploy the `delete-account` function. After the first sign-in the whole app works offline.

### Run

```bash
# Desk testing: sensors always on, no speed gate
flutter run --dart-define-from-file=env.json --dart-define=RESQ_SPEED_GATE=false

# Real driving: speed / activity gate on (default)
flutter run --dart-define-from-file=env.json
```

To test the crash flow without driving, use **System Test** on the Monitoring screen. For a real detection on a desk, use the flag above and give the phone a firm jolt, then keep it still for 4 seconds.

### Build a release APK

```bash
flutter build apk --release --dart-define-from-file=env.json
```

Create `android/key.properties` (git-ignored) with `storeFile`, `storePassword`, `keyAlias` and `keyPassword` to sign with your keystore. Without it the build falls back to the debug key, which is fine for a demo but not for publishing. Change `applicationId` (`com.example.risk_drive`) before publishing.

### Regenerate Hive adapters (only if the models change)

```bash
dart run build_runner build --delete-conflicting-outputs
```

## Testing

```bash
flutter analyze
flutter test
```

## Project status and known limitations

Core detection, the background service, the emergency flow and local storage are implemented. These parts are **built but not yet proven on a device**:

- Real GPS behaviour and the permission flows across devices.
- SMS and calls on a live SIM.
- Background behaviour across Android 13–15 and OEM battery policies.
- Model accuracy on real driving data. This is why the rules, not the model, raise the alert.

Other limits:

- Android only. Other platforms run the UI without native crash monitoring.
- A second model from the AI team (Random Forest) was delivered but is not wired into the app.
- The first sign-in needs internet and a Supabase configuration.
- `SEND_SMS` is a restricted permission on Google Play. Publishing there needs a Permissions Declaration or a different delivery path. Without the permission, nothing is sent automatically and the user must send each alert from the SMS composer.
- Recipient consent is modeled in the contact data but is not collected or enforced in the UI.
- The multi-channel coordinator under `lib/emergency/coordination/` is a tested skeleton and is not part of the live flow. WhatsApp is not implemented.
- No delivery confirmation: `sentToCarrier` means the phone handed the message to the carrier.

## Team

| Member | Part |
|---|---|
| Eslam Atef (team leader) | AI & Machine Learning: dataset, features, training, evaluation, the `.tflite` model |
| Menna Allah Kamal | Flutter UI & app structure |
| Shimaa Khaled | Android native and sensors: foreground service, sensor pipeline, permissions |
| Karim Mohamed | GPS & emergency system: location, contacts, the message, the response window |
| Beshoy Ayad | Integration, storage and testing |

Under the supervision of **Eng. Hany El Nemr**.

## Documentation

- [Defense presentation (PDF)](docs/presentation/ResQDrive-defense.pdf) · [PPTX](docs/presentation/ResQDrive-defense.pptx)
- [`supabase/README.md`](supabase/README.md): backend setup
- `docs/`: data model, integration, testing and Supabase guides
