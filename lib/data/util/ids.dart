import 'dart:math';

import 'package:uuid/uuid.dart';
import 'package:uuid/data.dart';

import '../enums/enums.dart';

/// Generates all ids used by the local database.
///
/// * Trips, accidents, log entries: UUIDv7 (time ordered).
/// * Contacts: UUIDv4 (random).
/// * Alerts: deterministic key, never random (docs/01 §6).
class IdGenerator {
  IdGenerator({Uuid? uuid, Random? random})
      : _uuid = uuid ?? const Uuid(),
        _random = random ?? Random.secure();

  final Uuid _uuid;
  final Random _random;

  int _lastV7Ms = 0;
  int _sequence = 0;

  /// A random UUIDv4 (contacts).
  String v4() => _uuid.v4();

  /// A time-ordered UUIDv7.
  ///
  /// The uuid package already puts the current millisecond in the first 48
  /// bits. We additionally use the 12 `rand_a` bits as a monotonic sequence so
  /// that ids generated inside the same millisecond still sort in creation
  /// order (needed for U14: box keys iterate chronologically).
  String v7() {
    var ms = DateTime.now().millisecondsSinceEpoch;
    if (ms < _lastV7Ms) {
      ms = _lastV7Ms;
    }

    if (ms == _lastV7Ms) {
      _sequence++;
      if (_sequence > 0x0FFF) {
        ms = _lastV7Ms + 1;
        _sequence = 0;
      }
    } else {
      _sequence = 0;
    }
    _lastV7Ms = ms;

    final randomBytes = List<int>.generate(10, (_) => _random.nextInt(256));
    // Byte 6 of the UUID keeps its high nibble for the version (7); the low
    // nibble plus byte 7 are the 12-bit rand_a sequence.
    randomBytes[0] = (randomBytes[0] & 0xF0) | ((_sequence >> 8) & 0x0F);
    randomBytes[1] = _sequence & 0xFF;

    return _uuid.v7(config: V7Options(ms, randomBytes));
  }

  /// The deterministic alert key: `{accidentId}:{contactId}:{channel}:{kind}`.
  ///
  /// Writing the same alert twice overwrites the same record instead of
  /// creating a duplicate (docs/01 §6).
  static String alertId({
    required String accidentId,
    required String contactId,
    required AlertChannel channel,
    required AlertKind kind,
  }) =>
      '$accidentId:$contactId:${channel.code}:${kind.code}';

  /// A short reference code shown inside every SMS, e.g. `A1B2`.
  ///
  /// It lets a receiver recognise a duplicate message after a crash resend.
  static String referenceCode(String id) {
    final cleaned = id.replaceAll(RegExp(r'[^0-9a-zA-Z]'), '').toUpperCase();
    if (cleaned.isEmpty) return '0000';
    if (cleaned.length >= 4) return cleaned.substring(0, 4);
    return cleaned.padRight(4, '0');
  }
}
