import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

  Future<bool> requestPermissions() async {
    if (!isSupported) return false;
    try {
      return (await _control.invokeMethod<bool>('requestPermissions')) ?? false;
    } on PlatformException catch (e) {
      debugPrint('requestPermissions failed: $e');
      return false;
    } on MissingPluginException catch (e) {
      debugPrint('requestPermissions unavailable: $e');
      return false;
    }
  }

  /// State of every permission the UI lists:
  /// {location, backgroundLocation, activityRecognition, notifications, call} -> granted?
  Future<Map<String, bool>> permissionStatus() async {
    if (!isSupported) return const <String, bool>{};
    try {
      final raw = await _control
          .invokeMapMethod<String, dynamic>('permissionStatus');
      return <String, bool>{
        for (final e in (raw ?? const <String, dynamic>{}).entries)
          e.key: e.value == true,
      };
    } on PlatformException catch (e) {
      debugPrint('permissionStatus failed: $e');
      return const <String, bool>{};
    } on MissingPluginException catch (e) {
      debugPrint('permissionStatus unavailable: $e');
      return const <String, bool>{};
    }
  }

  /// Asks for ONE permission (same keys as [permissionStatus]).
  /// Returns true when it is granted afterwards.
  Future<bool> requestPermission(String key) async {
    if (!isSupported) return false;
    try {
      return (await _control
              .invokeMethod<bool>('requestPermission', {'key': key})) ??
          false;
    } on PlatformException catch (e) {
      debugPrint('requestPermission failed: $e');
      return false;
    } on MissingPluginException catch (e) {
      debugPrint('requestPermission unavailable: $e');
      return false;
    }
  }

  /// Opens this app's page in Android settings (for permissions denied for good).
  Future<void> openAppSettings() => _invoke('openAppSettings');

  /// [speedGate] true  = sensors only wake up above ~25 km/h (real driving)
  ///              false = sensors always on (desk testing)
  Future<void> start({bool speedGate = true}) =>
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
