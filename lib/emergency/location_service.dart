import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'location_model.dart';

enum LocationPermissionState {
  granted,
  denied,
  permanentlyDenied,
  unknown,
}

enum LocationResultStatus {
  success,
  serviceDisabled,
  permissionDenied,
  permissionPermanentlyDenied,
  unavailable,
  error,
}

enum LocationTrackingStatus {
  stopped,
  starting,
  active,
  serviceDisabled,
  permissionDenied,
  permissionPermanentlyDenied,
  unavailable,
  error,
}

typedef LocationUpdateCallback = void Function(LocationModel location);
typedef TrackingStateCallback = void Function(LocationTrackingState state);

class LocationResult {
  const LocationResult({
    required this.status,
    this.location,
    this.message,
  });

  final LocationResultStatus status;
  final LocationModel? location;
  final String? message;

  bool get hasLocation => location != null;
}

class LocationTrackingState {
  const LocationTrackingState({
    required this.status,
    this.location,
    this.message,
  });

  final LocationTrackingStatus status;
  final LocationModel? location;
  final String? message;

  bool get isStarting => status == LocationTrackingStatus.starting;
  bool get isActive => status == LocationTrackingStatus.active;
  bool get isStopped => status == LocationTrackingStatus.stopped;
  bool get hasError =>
      status == LocationTrackingStatus.serviceDisabled ||
      status == LocationTrackingStatus.permissionDenied ||
      status == LocationTrackingStatus.permissionPermanentlyDenied ||
      status == LocationTrackingStatus.unavailable ||
      status == LocationTrackingStatus.error;
}

abstract class LocationDataSource {
  Future<bool> isLocationServiceEnabled();

  Future<LocationPermission> checkPermission();

  Future<LocationPermission> requestPermission();

  Future<Position> getCurrentPosition({required LocationSettings settings});

  Future<Position?> getLastKnownPosition();

  Stream<Position> getPositionStream({required LocationSettings settings});
}

class GeolocatorLocationDataSource implements LocationDataSource {
  const GeolocatorLocationDataSource();

  @override
  Future<bool> isLocationServiceEnabled() =>
      Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();

  @override
  Future<Position> getCurrentPosition({required LocationSettings settings}) =>
      Geolocator.getCurrentPosition(locationSettings: settings);

  @override
  Future<Position?> getLastKnownPosition() => Geolocator.getLastKnownPosition();

  @override
  Stream<Position> getPositionStream({required LocationSettings settings}) =>
      Geolocator.getPositionStream(locationSettings: settings);
}

/// Thin, testable wrapper around geolocator.
///
/// All platform failures are mapped to a [LocationResult] so the emergency flow
/// never crashes because GPS is off or permission was denied.
class LocationService {
  LocationService({LocationDataSource? dataSource})
      : _dataSource = dataSource ?? const GeolocatorLocationDataSource();

  static const Duration defaultEmergencyTimeout = emergencyLocationTimeout;

  static const LocationSettings _settings = LocationSettings(
    accuracy: LocationAccuracy.high,
  );

  static const LocationSettings _trackingSettings = LocationSettings(
    accuracy: LocationAccuracy.medium,
    distanceFilter: 5,
  );

  final LocationDataSource _dataSource;
  StreamSubscription<Position>? _positionSubscription;
  LocationUpdateCallback? _locationCallback;
  TrackingStateCallback? _trackingCallback;
  bool _isStarting = false;
  int _generation = 0;
  LocationModel? _latestLocation;

  bool get isTracking => _positionSubscription != null;

  LocationModel? get latestLocation => _latestLocation;

  Future<bool> isLocationServiceEnabled() async {
    try {
      return await _dataSource.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  Future<LocationPermissionState> checkPermission() async {
    try {
      return _mapPermission(await _dataSource.checkPermission());
    } catch (_) {
      return LocationPermissionState.unknown;
    }
  }

  Future<LocationPermissionState> requestPermission() async {
    try {
      return _mapPermission(await _dataSource.requestPermission());
    } catch (_) {
      return LocationPermissionState.unknown;
    }
  }

  Future<LocationResult> getCurrentLocation({
    Duration timeout = defaultEmergencyTimeout,
    bool allowLastKnownFallback = true,
  }) async {
    Future<LocationResult> fallback(
        LocationResultStatus status, String message) async {
      if (!allowLastKnownFallback) {
        return LocationResult(status: status, message: message);
      }
      final last = await _tryLastKnown(
        reason: status,
        reasonMessage: message,
      );
      return last ?? LocationResult(status: status, message: message);
    }

    try {
      final serviceEnabled = await _dataSource.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return await fallback(
          LocationResultStatus.serviceDisabled,
          'Location services are disabled.',
        );
      }

      var permission = await _dataSource.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await _dataSource.requestPermission();
      }

      if (!kIsWeb) {
        if (permission == LocationPermission.denied) {
          return await fallback(
            LocationResultStatus.permissionDenied,
            'Location permission was denied.',
          );
        }
        if (permission == LocationPermission.deniedForever) {
          return await fallback(
            LocationResultStatus.permissionPermanentlyDenied,
            'Location permission is permanently denied.',
          );
        }
      }

      final position = await _dataSource
          .getCurrentPosition(settings: _settings)
          .timeout(timeout);
      final location = LocationModel.fromPosition(
        position,
        source: LocationCaptureStatus.fresh,
        capturedAt: DateTime.now(),
      );
      if (isValidLocation(location, maxAge: maxFreshLocationAge)) {
        _latestLocation = location;
        return LocationResult(
          status: LocationResultStatus.success,
          location: location,
          message: describeLocationQuality(location),
        );
      }
      if (allowLastKnownFallback) {
        final last = await _tryLastKnown(
          reason: LocationResultStatus.unavailable,
          reasonMessage: 'Fresh GPS fix was invalid or low quality.',
        );
        if (last != null) return last;
      }
      return const LocationResult(
        status: LocationResultStatus.unavailable,
        message: 'Fresh GPS fix was invalid or too old/inaccurate.',
      );
    } on PermissionDeniedException catch (error) {
      return await fallback(
        LocationResultStatus.permissionDenied,
        error.message ?? 'Location permission was denied.',
      );
    } on LocationServiceDisabledException catch (error) {
      return await fallback(
        LocationResultStatus.serviceDisabled,
        error.toString(),
      );
    } on TimeoutException {
      if (allowLastKnownFallback) {
        final last = await _tryLastKnown(
          reason: LocationResultStatus.unavailable,
          reasonMessage: 'Location request timed out.',
          timedOut: true,
        );
        if (last != null) return last;
      }
      return const LocationResult(
        status: LocationResultStatus.unavailable,
        message: 'Location request timed out.',
      );
    } catch (error) {
      debugPrint('LocationService.getCurrentLocation error: $error');
      if (allowLastKnownFallback) {
        final last = await _tryLastKnown(
          reason: LocationResultStatus.error,
          reasonMessage: error.toString(),
        );
        if (last != null) return last;
      }
      return LocationResult(
        status: LocationResultStatus.error,
        message: error.toString(),
      );
    }
  }

  Future<LocationResult?> _tryLastKnown({
    required LocationResultStatus reason,
    required String reasonMessage,
    bool timedOut = false,
  }) async {
    try {
      final position = await _dataSource.getLastKnownPosition();
      if (position == null) return null;
      final location = LocationModel.fromPosition(
        position,
        source: timedOut
            ? LocationCaptureStatus.timeout
            : LocationCaptureStatus.lastKnown,
        capturedAt: DateTime.now(),
      );
      if (!isValidLocation(location, maxAge: maxLastKnownLocationAge)) {
        return null;
      }
      final age = location.age ?? Duration.zero;
      final labeled = location.copyWith(
        source: age > maxFreshLocationAge
            ? (timedOut
                ? LocationCaptureStatus.timeout
                : LocationCaptureStatus.lastKnown)
            : LocationCaptureStatus.lastKnown,
      );
      _latestLocation = labeled;
      return LocationResult(
        status: timedOut
            ? LocationResultStatus.unavailable
            : LocationResultStatus.success,
        location: labeled,
        message: '$reasonMessage ${describeLocationQuality(labeled)}'.trim(),
      );
    } catch (e) {
      debugPrint('LocationService last-known fallback failed: $e');
      return null;
    }
  }

  Future<LocationResult> startTracking({
    required LocationUpdateCallback onLocation,
    TrackingStateCallback? onState,
  }) async {
    if (_positionSubscription != null || _isStarting) {
      const message = 'Location tracking is already active.';
      _emitTrackingState(
        onState,
        LocationTrackingStatus.active,
        message: message,
      );
      return const LocationResult(
        status: LocationResultStatus.error,
        message: message,
      );
    }

    final generation = ++_generation;
    _isStarting = true;
    _locationCallback = onLocation;
    _trackingCallback = onState;
    _emitTrackingState(onState, LocationTrackingStatus.starting);

    try {
      final serviceEnabled = await _dataSource.isLocationServiceEnabled();
      if (!_isCurrent(generation)) return _stoppedDuringStart();
      if (!serviceEnabled) {
        _isStarting = false;
        _emitTrackingState(
          _trackingCallback,
          LocationTrackingStatus.serviceDisabled,
          message: 'Location services are disabled.',
        );
        return const LocationResult(
          status: LocationResultStatus.serviceDisabled,
          message: 'Location services are disabled.',
        );
      }

      var permission = await _dataSource.checkPermission();
      if (!_isCurrent(generation)) return _stoppedDuringStart();
      if (permission == LocationPermission.denied) {
        permission = await _dataSource.requestPermission();
      }
      if (!_isCurrent(generation)) return _stoppedDuringStart();

      if (!kIsWeb) {
        if (permission == LocationPermission.denied) {
          _isStarting = false;
          _emitTrackingState(
            _trackingCallback,
            LocationTrackingStatus.permissionDenied,
            message: 'Location permission was denied.',
          );
          return const LocationResult(
            status: LocationResultStatus.permissionDenied,
            message: 'Location permission was denied.',
          );
        }
        if (permission == LocationPermission.deniedForever) {
          _isStarting = false;
          _emitTrackingState(
            _trackingCallback,
            LocationTrackingStatus.permissionPermanentlyDenied,
            message: 'Location permission is permanently denied.',
          );
          return const LocationResult(
            status: LocationResultStatus.permissionPermanentlyDenied,
            message: 'Location permission is permanently denied.',
          );
        }
      }

      late final StreamSubscription<Position> subscription;
      subscription =
          _dataSource.getPositionStream(settings: _trackingSettings).listen(
        (position) {
          final location = LocationModel.fromPosition(position);
          if (isValidLocation(location)) _latestLocation = location;
          _locationCallback?.call(location);
          _emitTrackingState(
            _trackingCallback,
            LocationTrackingStatus.active,
            location: location,
          );
        },
        onError: (Object error, StackTrace stackTrace) {
          _handleStreamError(error);
        },
        onDone: () {
          if (identical(_positionSubscription, subscription)) {
            _positionSubscription = null;
            _emitTrackingState(
              _trackingCallback,
              LocationTrackingStatus.stopped,
            );
          }
        },
        cancelOnError: false,
      );
      _positionSubscription = subscription;
      _isStarting = false;
      _emitTrackingState(_trackingCallback, LocationTrackingStatus.active);
      return const LocationResult(
        status: LocationResultStatus.success,
        message: 'Live location tracking started.',
      );
    } on PermissionDeniedException catch (error) {
      if (!_isCurrent(generation)) return _stoppedDuringStart();
      _isStarting = false;
      _emitTrackingState(
        _trackingCallback,
        LocationTrackingStatus.permissionDenied,
        message: error.message,
      );
      return LocationResult(
        status: LocationResultStatus.permissionDenied,
        message: error.message,
      );
    } on LocationServiceDisabledException catch (error) {
      if (!_isCurrent(generation)) return _stoppedDuringStart();
      _isStarting = false;
      _emitTrackingState(
        _trackingCallback,
        LocationTrackingStatus.serviceDisabled,
        message: error.toString(),
      );
      return LocationResult(
        status: LocationResultStatus.serviceDisabled,
        message: error.toString(),
      );
    } on TimeoutException catch (_) {
      if (!_isCurrent(generation)) return _stoppedDuringStart();
      _isStarting = false;
      _emitTrackingState(
        _trackingCallback,
        LocationTrackingStatus.unavailable,
        message: 'Location request timed out.',
      );
      return const LocationResult(
        status: LocationResultStatus.unavailable,
        message: 'Location request timed out.',
      );
    } catch (error) {
      if (!_isCurrent(generation)) return _stoppedDuringStart();
      _isStarting = false;
      _emitTrackingState(
        _trackingCallback,
        LocationTrackingStatus.error,
        message: error.toString(),
      );
      return LocationResult(
        status: LocationResultStatus.error,
        message: error.toString(),
      );
    }
  }

  Future<void> stopTracking() async {
    final callback = _trackingCallback;
    _generation++;
    _isStarting = false;
    await _cancelSubscription();
    _emitTrackingState(callback, LocationTrackingStatus.stopped);
    _locationCallback = null;
    _trackingCallback = null;
  }

  Future<void> dispose() => stopTracking();

  bool _isCurrent(int generation) => generation == _generation;

  LocationResult _stoppedDuringStart() {
    _isStarting = false;
    return const LocationResult(
      status: LocationResultStatus.unavailable,
      message: 'Location tracking was stopped before it started.',
    );
  }

  Future<void> _cancelSubscription() async {
    final subscription = _positionSubscription;
    _positionSubscription = null;
    if (subscription != null) await subscription.cancel();
  }

  Future<void> _handleStreamError(Object error) async {
    if (_positionSubscription == null) return;

    final callback = _trackingCallback;
    _generation++;
    await _cancelSubscription();

    if (error is PermissionDeniedException) {
      final permission = await checkPermission();
      final status = permission == LocationPermissionState.permanentlyDenied
          ? LocationTrackingStatus.permissionPermanentlyDenied
          : LocationTrackingStatus.permissionDenied;
      _emitTrackingState(
        callback,
        status,
        message: 'Location permission changed while tracking.',
      );
      return;
    }

    if (error is LocationServiceDisabledException) {
      _emitTrackingState(
        callback,
        LocationTrackingStatus.serviceDisabled,
        message: 'Location services were disabled while tracking.',
      );
      return;
    }

    if (error is TimeoutException) {
      _emitTrackingState(
        callback,
        LocationTrackingStatus.unavailable,
        message: 'Location tracking timed out.',
      );
      return;
    }

    _emitTrackingState(
      callback,
      LocationTrackingStatus.error,
      message: error.toString(),
    );
  }

  void _emitTrackingState(
    TrackingStateCallback? callback,
    LocationTrackingStatus status, {
    LocationModel? location,
    String? message,
  }) {
    callback?.call(
      LocationTrackingState(
        status: status,
        location: location,
        message: message,
      ),
    );
  }

  LocationPermissionState _mapPermission(LocationPermission permission) {
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationPermissionState.granted;
      case LocationPermission.denied:
        return LocationPermissionState.denied;
      case LocationPermission.deniedForever:
        return LocationPermissionState.permanentlyDenied;
      case LocationPermission.unableToDetermine:
        return LocationPermissionState.unknown;
    }
  }
}
