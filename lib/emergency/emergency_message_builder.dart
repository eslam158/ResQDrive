import '../data/data.dart';

class EmergencyMessageMetrics {
  const EmergencyMessageMetrics({
    required this.encoding,
    required this.segmentCount,
    required this.length,
  });

  final String encoding; // gsm-7 or ucs-2
  final int segmentCount;
  final int length;

  bool get isMultiSegment => segmentCount > 1;
}

/// Builds the text handed to every emergency contact.
///
/// The message is intentionally self-contained and must not claim actions that
/// did not happen (no auto-contacted emergency services, no auto-sent SMS).
class EmergencyMessageBuilder {
  const EmergencyMessageBuilder({this.languageCode = 'ar'});

  final String languageCode;

  bool get _isArabic => languageCode.toLowerCase().startsWith('ar');

  static const int maxRecommendedSegments = 2;

  String build({
    required Accident accident,
    required List<EmergencyContact> contacts,
    String? note,
    String? callbackNumber,
    String? userName,
    bool includeLocationLink = true,
  }) {
    final full = _buildCore(
      accident: accident,
      note: note,
      callbackNumber: callbackNumber,
      userName: userName,
      includeLocationLink: includeLocationLink,
      compact: false,
    );
    final metrics = estimateSms(full);
    if (metrics.segmentCount <= maxRecommendedSegments) return full;
    return _buildCore(
      accident: accident,
      note: note,
      callbackNumber: callbackNumber,
      userName: userName,
      includeLocationLink: includeLocationLink,
      compact: true,
    );
  }

  String _buildCore({
    required Accident accident,
    required String? note,
    required String? callbackNumber,
    required String? userName,
    required bool includeLocationLink,
    required bool compact,
  }) {
    final when = _formatDateTime(accident.detectedAt);
    final coords = _coordinates(accident);
    final mapsUrl = includeLocationLink ? _mapsUrl(accident) : null;
    final safeNote = _sanitizeInline(note, maxLength: 120);
    final safeName = _sanitizeInline(userName, maxLength: 40);
    final safeCallback = _sanitizePhone(callbackNumber);

    if (_isArabic) {
      final ar = StringBuffer();
      ar.writeln(
          'ResQDrive: \u062A\u0646\u0628\u064A\u0647 \u0637\u0648\u0627\u0631\u0626');
      if (safeName != null) {
        ar.writeln('\u0627\u0644\u0627\u0633\u0645: $safeName');
      }
      ar.writeln(compact
          ? '\u0627\u0634\u062A\u0628\u0627\u0647 \u062D\u0627\u062F\u062B \u0637\u0631\u064A\u0642. \u0645\u0631\u062C\u0639: ${accident.referenceCode}'
          : '\u0642\u062F \u064A\u0643\u0648\u0646 \u0635\u0627\u062D\u0628 \u0647\u0630\u0627 \u0627\u0644\u0647\u0627\u062A\u0641 \u062A\u0639\u0631\u0636 \u0644\u062D\u0627\u062F\u062B \u0637\u0631\u064A\u0642.');
      if (!compact) {
        ar.writeln(
            '\u0627\u0644\u0645\u0631\u062C\u0639: ${accident.referenceCode}');
      }
      ar.writeln('\u0627\u0644\u0648\u0642\u062A: $when');
      if (coords != null) {
        // Coordinates are written out so the message still locates the car
        // when the recipient has no data to open the map link.
        ar.writeln('\u0627\u0644\u0645\u0648\u0642\u0639: $coords');
        if (mapsUrl != null) {
          ar.writeln('\u0627\u0644\u062E\u0631\u064A\u0637\u0629: $mapsUrl');
        }
      } else {
        ar.writeln(
            '\u0627\u0644\u0645\u0648\u0642\u0639: \u063A\u064A\u0631 \u0645\u062A\u0627\u062D \u062D\u0627\u0644\u064A\u0627\u064B.');
      }
      if (safeCallback != null) {
        ar.writeln('\u0644\u0644\u0627\u062A\u0635\u0627\u0644: $safeCallback');
      }
      if (safeNote != null) {
        ar.writeln('\u0645\u0644\u0627\u062D\u0638\u0629: $safeNote');
      }
      ar.writeln(compact
          ? '\u064A\u0631\u062C\u0649 \u0627\u0644\u062A\u0648\u0627\u0635\u0644 \u0623\u0648 \u0627\u0644\u0627\u062A\u0635\u0627\u0644 \u0628\u0627\u0644\u0625\u0633\u0639\u0627\u0641.'
          : '\u064A\u0631\u062C\u0649 \u0627\u0644\u062A\u0648\u0627\u0635\u0644 \u0641\u0648\u0631\u0627\u064B \u0623\u0648 \u0627\u0644\u0627\u062A\u0635\u0627\u0644 \u0628\u062E\u062F\u0645\u0627\u062A \u0627\u0644\u0637\u0648\u0627\u0631\u0626 \u0625\u0630\u0627 \u0623\u0645\u0643\u0646.');
      return ar.toString().trim();
    }

    final b = StringBuffer();
    b.writeln('ResQDrive emergency alert');
    if (safeName != null) {
      b.writeln('Person: $safeName');
    }
    b.writeln(compact
        ? 'Possible road accident. Ref: ${accident.referenceCode}'
        : 'The owner of this phone may have been in a road accident.');
    if (!compact) {
      b.writeln('Ref: ${accident.referenceCode}');
    }
    b.writeln('Time: $when');
    if (coords != null) {
      // Coordinates first: the recipient can read them out to emergency
      // services even with no data, and the link is there when they can open it.
      b.writeln('Location: $coords');
      if (mapsUrl != null) b.writeln('Map: $mapsUrl');
    } else {
      b.writeln('Location: unavailable.');
    }
    if (safeCallback != null) {
      b.writeln('Callback: $safeCallback');
    }
    if (safeNote != null) {
      b.writeln('Note: $safeNote');
    }
    b.writeln(compact
        ? 'Please call back or contact emergency services.'
        : 'Please call back or contact emergency services if you can.');
    return b.toString().trim();
  }

  static EmergencyMessageMetrics estimateSms(String message) {
    final isGsm = _isGsm7(message);
    if (isGsm) {
      final units = _gsmSeptetUnits(message);
      const single = 160;
      const concat = 153;
      final segments = units <= single ? 1 : ((units + concat - 1) ~/ concat);
      return EmergencyMessageMetrics(
          encoding: 'gsm-7',
          segmentCount: segments,
          length: message.runes.length);
    }
    final length = message.runes.length;
    const single = 70;
    const concat = 67;
    final segments = length <= single ? 1 : ((length + concat - 1) ~/ concat);
    return EmergencyMessageMetrics(
        encoding: 'ucs-2', segmentCount: segments, length: length);
  }

  static bool _isGsm7(String text) {
    // Conservative: Arabic/emoji/non-basic chars => UCS-2.
    const basic =
        "@?\$???????\n??\r???_????????????? !\"#?%&'()*+,-./0123456789:;<=>?"
        "?ABCDEFGHIJKLMNOPQRSTUVWXYZ??????abcdefghijklmnopqrstuvwxyz?????";
    const ext = "^{}\\[~]|?";
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (basic.contains(ch) || ext.contains(ch)) continue;
      return false;
    }
    return true;
  }

  static int _gsmSeptetUnits(String text) {
    const ext = "^{}\\[~]|?";
    var units = 0;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      units += ext.contains(ch) ? 2 : 1;
    }
    return units;
  }

  static String _formatDateTime(int ms) {
    final date = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(hour12)}:${two(date.minute)} $period';
  }

  static String? _coordinates(Accident accident) {
    final lat = accident.lat;
    final lng = accident.lng;
    if (lat == null || lng == null) return null;
    if (!lat.isFinite || !lng.isFinite) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    if (lat == 0 && lng == 0) return null;
    return '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
  }

  static String? _mapsUrl(Accident accident) {
    final coords = _coordinates(accident);
    if (coords == null) return null;
    final parts = coords.split(', ');
    return 'https://maps.google.com/?q=${parts[0]},${parts[1]}';
  }

  static String? _sanitizeInline(String? value, {required int maxLength}) {
    if (value == null) return null;
    final cleaned = value
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return null;
    // Remove emoji/other non-BMP where possible by keeping BMP chars for SMS safety.
    final bmp = String.fromCharCodes(cleaned.runes.where((r) => r <= 0xFFFF));
    final safe = bmp.trim().isEmpty ? cleaned : bmp.trim();
    if (safe.length <= maxLength) return safe;
    return '${safe.substring(0, maxLength - 1).trimRight()}...';
  }

  static String? _sanitizePhone(String? value) {
    if (value == null) return null;
    final cleaned = value.trim();
    if (cleaned.isEmpty) return null;
    final ok = RegExp(r'^\+?[0-9][0-9\s\-]{6,18}$').hasMatch(cleaned);
    return ok ? cleaned : null;
  }
}
