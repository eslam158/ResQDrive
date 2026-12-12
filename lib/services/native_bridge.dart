import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Permission state returned by the Android runtime permission flow.
class NativePermissionSummary {
  const NativePermissionSummary({
    required this.location,
    required this.sms,
    required this.call,
    required this.activityRecognition,
    required this.notifications,
  });

  final bool location;
  final bool sms;
  final bool call;
  final bool activityRecognition;
  final bool notifications;

  bool get allGranted =>
      location && sms && call && activityRecognition && notifications;
}

/// Flutter <-> Kotlin bridge (Android only).
///
/// Commands  : MethodChannel  "resqdrive/control"
/// Events    : EventChannel   "resqdrive/events"   (Map with a "type" key)
///
/// Event types sent by Kotlin:
///   status     {monitoring, sensorsActive, speedGate, hasAccelerometer, hasGyroscope,
///               hasBarometer, locationPermission, gpsEnabled, modelReady, modelError,
///               specVerified, modelDrivesAlert}
///   speed      {speedKmh, moving, lat, lon}
///   sensor     {ax, ay, az, gx, gy, gz, accMagnitude, gyroMagnitude, windowFill}   (2 Hz)
///   impact     {horizontalImpact}
///   crash      {source: "rules"|"model", timestamp, speedKmh, lat, lon, ...}
///   falseAlarm {reason, avgGyro, avgAccDeviation}
///   prediction {label, probabilities, labels, windowFill, trigger, specVerified}
///   modelError {message}
class NativeBridge {
  NativeBridge._();
  static final NativeBridge instance = NativeBridge._();

  static const MethodChannel _control = MethodChannel('resqdrive/control');
  static const EventChannel _events = EventChannel('resqdrive/events');

  /// false on web / iOS / desktop -> the UI keeps working in demo mode.
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<Map<String, dynamic>> get events {
    if (!isSupported) return const Stream.empty();
    return _events
        .receiveBroadcastStream()
        .map((e) => Map<String, dynamic>.from(e as Map));
  }

  Future<NativePermissionSummary> requestPermissions() async {
    if (!isSupported) {
      return const NativePermissionSummary(
        location: false,
        sms: false,
        call: false,
        activityRecognition: false,
        notifications: false,
      );
    }
    try {
      final raw = await _control.invokeMethod<Map<Object?, Object?>>(
        'requestPermissions',
      );
      bool value(String key) => raw?[key] == true;
      return NativePermissionSummary(
        location: value('location'),
        sms: value('sms'),
        call: value('call'),
        activityRecognition: value('activityRecognition'),
        notifications: value('notifications'),
      );
    } on PlatformException catch (e) {
      debugPrint('requestPermissions failed: $e');
    } on MissingPluginException catch (e) {
      debugPrint('requestPermissions unavailable: $e');
    }
    return const NativePermissionSummary(
      location: false,
      sms: false,
      call: false,
      activityRecognition: false,
      notifications: false,
    );
  }

  /// [speedGate] true  = sensors only wake up above ~25 km/h (real driving)
  ///              false = sensors always on (desk testing)
  Future<void> start({bool speedGate = false}) =>
      _invoke('start', {'speedGate': speedGate});

  Future<void> stop() => _invoke('stop');

  /// Silences the crash flash + voice (the "I am OK" button).
  Future<void> stopAlarm() => _invoke('stopAlarm');

  /// Asks Kotlin to re-send a "status" event.
  Future<void> refreshStatus() => _invoke('status');

  Future<void> _invoke(String method, [Object? args]) async {
    if (!isSupported) return;
    try {
      await _control.invokeMethod<void>(method, args);
    } on PlatformException catch (e) {
      debugPrint('$method failed: $e');
    } on MissingPluginException catch (e) {
      debugPrint('$method unavailable: $e');
    }
  }
}
