# Closed-app alert path — how to test it on a phone

A crash detected while the app is swiped away (only the foreground service alive) has to run the
countdown and send the SMS anyway, and the app has to show what really happened the next time it
opens. Two paths do that, and which one runs depends on whether a Flutter UI exists:

- **App open or in the background:** the Flutter emergency layer runs the countdown and the send.
  The countdown is on screen.
- **App swiped away (no Flutter UI):** the native path (`NativeEmergency.kt`) runs the countdown and
  the send, and reports every result into `native_outbox.jsonl`, which the app ingests when it opens.

This file covers the second one, because it is the one nobody can see on screen.

## Before you start

1. Build and install the branch (`flutter run`, or `flutter build apk --debug` and install the APK).
2. Permissions: Settings → Apps → ResQDrive → Permissions → **SMS** = Allow, **Location** = Allow.
   On a sideloaded build SMS is a restricted permission; if the SMS switch is greyed out, use the
   three-dot menu → **Allow restricted settings** first. Not every handset offers that switch.
3. At least one **active** emergency contact with a phone number, and that person agreed to receive
   test messages. Do not use 123 or any emergency number for a test.
4. USB debugging on, so you can watch the log:
   `adb logcat -s RESQ`
5. Note the countdown length in Settings (5–30 s). The steps below use it as "N seconds".

## Test 1 — the alert still goes out with the app closed

1. Open the app → Monitoring → **Start**. The notification "ResQDrive is protecting you" appears.
2. Swipe the app out of the recent-apps list. The notification must stay: the service is still alive.
3. Make a real impact: hit the phone firmly against your open palm, or shake it hard for a second.
   The detector needs a genuine jolt; a gentle tap does nothing.
4. Within a second a high-priority notification **"Possible crash detected"** appears with a
   countdown and an **"I'm OK"** button. Do not touch it.
5. After N seconds the SMS leaves the phone and the notification changes to
   **"Alert sent to 1 of 1 contact(s)"** (or "Sending the alert…" first, then the count).
6. Check the contact's phone: one SMS with the reference code, time, coordinates and map link.
7. Open ResQDrive again and look at **History** and the **Emergency** tab:
   - the accident is there with its time and location;
   - its alert is marked **sent**, with the exact text that was sent;
   - there is **no "send" button offered for that alert**, because it already went out.

### Log lines to expect (`adb logcat -s RESQ`)

```
[NATIVE] crash with no UI: countdown 10s, 1 contact(s), autoCall=false
[NATIVE] countdown over -> sending alerts
[SMS] sending 1 part(s) (...) to ***1234
[SMS] handed to carrier: ***1234
[NATIVE] done: 1/1 contact(s) messaged
```

If you see `[SMS] refused: SEND_SMS not granted`, the permission in step 2 did not take effect and
nothing is sent; fix the permission and repeat.

## Test 2 — "I'm OK" cancels before anything is sent

1. Repeat steps 1–4 above.
2. Tap **"I'm OK"** in the notification before the countdown ends.
3. The contact's phone must receive **nothing**. The notification disappears.
4. Open the app: the accident is there and marked **cancelled**, with no sent alert.

Log lines: `[NATIVE] countdown cancelled by the user`.

## Test 3 — with the app open, the countdown is on screen

1. Open the app → Monitoring → Start, and leave the app on screen.
2. Make the same impact.
3. The in-app countdown screen must appear (the native notification is not used in this case), and
   after it ends the alert is sent and shown on the Emergency tab.

This is the path that already worked; it must keep working.

## What still cannot work

- **No SMS permission:** Android withholds SMS from apps installed outside Play until the owner
  allows it. Without the grant nothing is sent by either path; the app records the alert as failed.
- **Process killed by the system while the service is also gone:** the countdown lives in the
  service. If Android kills the whole app (force stop, or a vendor battery manager), the service
  restarts (START_STICKY) but a crash that happened in between is not detected at all.
- **No internet needed:** both paths send over the cellular radio only. Mobile data and Wi-Fi can be
  off. Airplane mode turns the radio off too, so SMS cannot leave.
