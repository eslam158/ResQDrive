/// Normalizes phone numbers to a canonical form for dedupe/storage.
///
/// Existing Egyptian mobile shortcuts remain supported for backward compatibility:
/// * `01200000000`            -> `+201200000000`
/// * `+20 120 000 0000`       -> `+201200000000`
/// * `0020 120 000 0000`      -> `+201200000000`
///
/// International numbers are accepted when they can be normalized to a
/// conservative E.164 form (`+` + country code + subscriber, 8..15 digits).
/// This does NOT prove the recipient consented or that the number is reachable.
class PhoneNormalizer {
  PhoneNormalizer._();

  static final RegExp _egyptianMobile = RegExp(r'^\+20(10|11|12|15)\d{8}$');
  static final RegExp _e164 = RegExp(r'^\+[1-9]\d{7,14}$');

  /// Returns canonical phone value, or `null` when invalid/unsupported.
  static String? normalize(String raw) {
    final input = _toAsciiDigits(raw).trim();
    if (input.isEmpty) return null;

    final hasPlus = input.startsWith('+');
    final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;

    // Preserve existing Egyptian local/00 formats.
    if (!hasPlus) {
      if (digits.startsWith('00')) {
        final intl = '+${digits.substring(2)}';
        final egyptian = _normalizeEgyptianIntlCandidate(intl);
        if (_egyptianMobile.hasMatch(egyptian)) return egyptian;
        return _e164.hasMatch(intl) ? intl : null;
      }
      if (digits.startsWith('20') && digits.length >= 12) {
        final candidate = _normalizeEgyptianIntlCandidate('+$digits');
        if (_egyptianMobile.hasMatch(candidate)) return candidate;
      }
      if (digits.startsWith('0') && digits.length == 11) {
        final e164 = '+20${digits.substring(1)}';
        return _egyptianMobile.hasMatch(e164) ? e164 : null;
      }
      if (digits.length == 10 &&
          RegExp(r'^(10|11|12|15)\d{8}$').hasMatch(digits)) {
        final e164 = '+20$digits';
        return _egyptianMobile.hasMatch(e164) ? e164 : null;
      }
      // No country code and not a known Egyptian local mobile: reject.
      return null;
    }

    final candidate = '+$digits';
    final egyptian = _normalizeEgyptianIntlCandidate(candidate);
    if (_egyptianMobile.hasMatch(egyptian)) return egyptian;
    return _e164.hasMatch(candidate) ? candidate : null;
  }

  /// Like [normalize] but throws [PhoneFormatException] on invalid input.
  static String normalizeOrThrow(String raw) {
    final value = normalize(raw);
    if (value == null) throw const PhoneFormatException();
    return value;
  }

  static bool isValid(String raw) => normalize(raw) != null;

  static String _normalizeEgyptianIntlCandidate(String candidate) {
    if (!candidate.startsWith('+20')) return candidate;
    final digits = candidate.substring(1); // remove +
    final national = _stripEgyptianCountryCode(digits);
    if (national == null) return candidate;
    return '+20$national';
  }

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
      // Arabic-Indic
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(0x30 + (rune - 0x0660));
      }
      // Extended Arabic-Indic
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
/// numbers are personal data and must never be logged.
class PhoneFormatException implements Exception {
  const PhoneFormatException();

  @override
  String toString() => 'PhoneFormatException: invalid phone number format';
}
