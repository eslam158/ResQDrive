import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:risk_drive/data/data.dart';
import 'package:risk_drive/emergency/emergency_message_builder.dart';
import 'package:risk_drive/emergency/location_model.dart';
import 'package:risk_drive/emergency/location_service.dart';

Position _pos({
  required double lat,
  required double lng,
  double accuracy = 10,
  DateTime? ts,
  double speed = 0,
}) {
  final t = ts ?? DateTime.now();
  return Position(
    latitude: lat,
    longitude: lng,
    timestamp: t,
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 1,
    heading: 0,
    headingAccuracy: 1,
    speed: speed,
    speedAccuracy: 1,
  );
}

class _FakeLocationSource implements LocationDataSource {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  Position? current;
  Position? lastKnown;
  Object? currentError;
  Duration delay = Duration.zero;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async => permission;
  @override
  Future<Position?> getLastKnownPosition() async => lastKnown;
  @override
  Future<Position> getCurrentPosition(
      {required LocationSettings settings}) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final err = currentError;
    if (err != null) throw err;
    final p = current;
    if (p == null) throw TimeoutException('no fix');
    return p;
  }

  @override
  Stream<Position> getPositionStream({required LocationSettings settings}) =>
      const Stream.empty();
}

void main() {
  group('LocationModel validation', () {
    test('rejects invalid coordinates and accepts valid ones', () {
      expect(isValidLocationCoordinates(0, 0), isFalse);
      expect(isValidLocationCoordinates(91, 31), isFalse);
      expect(isValidLocationCoordinates(30.0444, 31.2357), isTrue);
    });

    test('rejects stale/poor-accuracy and accepts fresh good fix', () {
      final fresh = LocationModel(
        latitude: 30.0,
        longitude: 31.0,
        accuracy: 20,
        timestamp: DateTime.now().subtract(const Duration(seconds: 30)),
        capturedAt: DateTime.now(),
      );
      expect(isValidLocation(fresh, maxAge: maxFreshLocationAge), isTrue);

      final stale = fresh.copyWith(
          timestamp: DateTime.now().subtract(const Duration(minutes: 10)));
      expect(isValidLocation(stale, maxAge: maxFreshLocationAge), isFalse);

      final poor = fresh.copyWith(accuracy: 500);
      expect(isValidLocation(poor, maxAge: maxFreshLocationAge), isFalse);
    });
  });

  group('LocationService', () {
    test('returns fresh location', () async {
      final src = _FakeLocationSource()
        ..current = _pos(lat: 30.1, lng: 31.2, accuracy: 12);
      final svc = LocationService(dataSource: src);
      final r = await svc.getCurrentLocation(
          timeout: const Duration(milliseconds: 50));
      expect(r.status, LocationResultStatus.success);
      expect(r.location?.source, LocationCaptureStatus.fresh);
      expect(r.location?.latitude, 30.1);
    });

    test('falls back to last known on timeout and labels not fresh', () async {
      final src = _FakeLocationSource()
        ..delay = const Duration(milliseconds: 80)
        ..lastKnown = _pos(
            lat: 30.2,
            lng: 31.3,
            accuracy: 30,
            ts: DateTime.now().subtract(const Duration(minutes: 3)));
      final svc = LocationService(dataSource: src);
      final r = await svc.getCurrentLocation(
          timeout: const Duration(milliseconds: 10));
      expect(r.location, isNotNull);
      expect(r.location!.source, isNot(LocationCaptureStatus.fresh));
      expect(r.message, contains('Location request timed out'));
      expect(r.message, contains('last known location'));
    });

    test('permission denied returns unavailable fallback when no last known',
        () async {
      final src = _FakeLocationSource()..permission = LocationPermission.denied;
      final svc = LocationService(dataSource: src);
      final r = await svc.getCurrentLocation();
      expect(r.status, LocationResultStatus.permissionDenied);
      expect(r.location, isNull);
    });

    test('service disabled returns explicit status', () async {
      final src = _FakeLocationSource()..serviceEnabled = false;
      final svc = LocationService(dataSource: src);
      final r = await svc.getCurrentLocation();
      expect(r.status, LocationResultStatus.serviceDisabled);
      expect(r.hasLocation, isFalse);
    });

    test('invalid current fix is not reported as fresh success', () async {
      final src = _FakeLocationSource()
        ..current = _pos(lat: 0, lng: 0, accuracy: 5);
      final svc = LocationService(dataSource: src);
      final r = await svc.getCurrentLocation(
          timeout: const Duration(milliseconds: 50));
      expect(r.status, isNot(LocationResultStatus.success));
      expect(r.location, isNull);
    });
  });

  group('EmergencyMessageBuilder', () {
    Accident accident({double? lat, double? lng}) => Accident(
          id: 'a1',
          detectedAt: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
          eventClass: EventClass.crash,
          confidence: 0.9,
          severity: Severity.severe,
          detectionSource: DetectionSource.aiCnn,
          status: AccidentStatus.alertTriggered,
          triggerReason: TriggerReason.countdownExpired,
          alertSummary: AlertSummary.pending,
          updatedAt: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
          lat: lat,
          lng: lng,
          locationAccuracyM: lat == null ? null : 12,
        );

    test('Arabic includes maps link only for valid coords', () {
      const b = EmergencyMessageBuilder(languageCode: 'ar');
      final msg = b.build(
          accident: accident(lat: 30.0444, lng: 31.2357), contacts: const []);
      expect(msg, contains('https://maps.google.com/?q=30.044400,31.235700'));
      expect(msg.contains('??? ????') && !msg.contains('??????: https://'),
          isFalse);
      expect(msg.toLowerCase().contains('sms was sent'), isFalse);
    });

    test('missing/invalid location is explicit', () {
      const b = EmergencyMessageBuilder(languageCode: 'en');
      final missing = b.build(accident: accident(), contacts: const []);
      expect(missing, contains('Location: unavailable'));
      final invalid =
          b.build(accident: accident(lat: 0, lng: 0), contacts: const []);
      expect(invalid, contains('Location: unavailable'));
      expect(invalid, isNot(contains('maps.google.com')));
    });

    test('Arabic uses UCS-2 and long text can be multi-segment', () {
      const b = EmergencyMessageBuilder(languageCode: 'ar');
      final long = b.build(
        accident: accident(lat: 30.0, lng: 31.0),
        contacts: const [],
        note: '???? ???? ???? ??? ?????? ?????? ???? ???????? ??????? ' * 6,
        userName: '??? ???? ??? ??? ??? ??? ???',
      );
      final m = EmergencyMessageBuilder.estimateSms(long);
      expect(m.encoding, 'ucs-2');
      expect(m.segmentCount, greaterThan(1));
    });

    test('very long english falls back to compact message', () {
      const b = EmergencyMessageBuilder(languageCode: 'en');
      final msg = b.build(
        accident: accident(lat: 30.0, lng: 31.0),
        contacts: const [],
        note: 'A' * 500,
        callbackNumber: '+201234567890',
        userName: 'Very Long Name That Should Be Trimmed',
      );
      final m = EmergencyMessageBuilder.estimateSms(msg);
      expect(m.segmentCount, lessThanOrEqualTo(3));
      expect(msg, contains('https://maps.google.com/'));
      expect(msg, contains('+201234567890'));
    });

    test('missing callback is omitted safely', () {
      const b = EmergencyMessageBuilder(languageCode: 'en');
      final msg = b.build(
          accident: accident(lat: 30, lng: 31),
          contacts: const [],
          callbackNumber: 'bad-number');
      expect(msg.toLowerCase(), isNot(contains('callback: bad-number')));
    });
  });
}
