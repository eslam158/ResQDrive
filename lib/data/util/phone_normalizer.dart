/// Normalizes phone numbers to E.164 so duplicate contacts and SMS failures
/// caused by formatting differences are impossible (docs/01 §4).
///
/// Supported inputs (Egyptian mobiles only):
/// * `01200000000`            -> `+201200000000`
/// * `+20 120 000 0000`       -> `+201200000000`
/// * `0020 120 000 0000`      -> `+201200000000`
/// * `0120-000-0000`          -> `+201200000000`
/// * Arabic-Indic digits      -> converted to ASCII first
///
/// The result is always `+20` followed by one of the mobile prefixes
/// `10`, `11`, `12`, `15` and eight more digits.
class PhoneNormalizer {
  PhoneNormalizer._();

  static final RegExp _egyptianMobile = RegExp(r'^\+20(10|11|12|15)\d{8}$');

  /// Returns the E.164 value, or `null` when the input is not a valid
  /// Egyptian mobile number.
  static String? normalize(String raw) {
    var value = _toAsciiDigits(raw).trim();
    if (value.isEmpty) return null;

    // Keep at most one leading '+', then strip every separator.
    final hasPlus = value.startsWith('+');
    value = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (value.isEmpty) return null;

    String? national;
    if (hasPlus) {
      national = _stripEgyptianCountryCode(value);
    } else if (value.startsWith('00')) {
      national = _stripEgyptianCountryCode(value.substring(2));
    } else if (value.startsWith('20') && value.length >= 12) {
      national = _stripEgyptianCountryCode(value);
    } else if (value.startsWith('0') && value.length == 11) {
      national = value.substring(1);
    } else if (value.length == 10) {
      // User typed the national number without the leading zero.
      national = value;
    }

    if (national == null || national.length != 10) return null;
    final e164 = '+20$national';
    return _egyptianMobile.hasMatch(e164) ? e164 : null;
  }

  /// Like [normalize] but throws [PhoneFormatException] on invalid input.
  static String normalizeOrThrow(String raw) {
    final value = normalize(raw);
    if (value == null) throw const PhoneFormatException();
    return value;
  }

  static bool isValid(String raw) => normalize(raw) != null;

  /// Returns the 10-digit national part, or `null` when the country code is
  /// not Egypt or the length is impossible.
  static String? _stripEgyptianCountryCode(String digits) {
    if (!digits.startsWith('20')) return null;
    var national = digits.substring(2);
    // Tolerate `+20 012...` (country code followed by a national leading 0).
    if (national.length == 11 && national.startsWith('0')) {
      national = national.substring(1);
    }
    if (national.length != 10) return null;
    return national;
  }

  static String _toAsciiDigits(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      // Arabic-Indic ٠..٩
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(0x30 + (rune - 0x0660));
      }
      // Extended Arabic-Indic ۰..۹
      else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(0x30 + (rune - 0x06F0));
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }
}

/// Thrown for invalid phone numbers.
///
/// The message deliberately does not include the raw phone number: phone
/// numbers are personal data and must never be logged (docs/06 §8).
class PhoneFormatException implements Exception {
  const PhoneFormatException();

  @override
  String toString() => 'PhoneFormatException: not a valid Egyptian mobile number';
}
