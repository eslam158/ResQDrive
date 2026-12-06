import '../data/data.dart';

/// Builds the text handed to every emergency contact.
///
/// The message is intentionally self-contained (reference code, time and a map
/// link) because it has to make sense even if the recipient only ever sees this
/// single SMS.
class EmergencyMessageBuilder {
  const EmergencyMessageBuilder({this.languageCode = 'ar'});

  final String languageCode;

  bool get _isArabic => languageCode == 'ar';

  String build({
    required Accident accident,
    required List<EmergencyContact> contacts,
    String? note,
  }) {
    final when = _formatDateTime(accident.detectedAt);
    final mapsUrl = _mapsUrl(accident);
    final buffer = StringBuffer();

    buffer.writeln(
      _isArabic
          ? '🚨 تنبيه طوارئ من ResQDrive (Risk Drive)'
          : '🚨 ResQDrive (Risk Drive) emergency alert',
    );
    buffer.writeln();

    if (_isArabic) {
      buffer.writeln('احتمال تعرض صاحب هذا الهاتف لحادث مروري.');
      buffer.writeln('الرمز: ${accident.referenceCode}');
      buffer.writeln('الوقت: $when');
      if (mapsUrl != null) {
        buffer.writeln('الموقع: $mapsUrl');
      } else {
        buffer.writeln('الموقع: غير متاح حاليًا.');
      }
    } else {
      buffer.writeln('The owner of this phone may have been in a road accident.');
      buffer.writeln('Reference: ${accident.referenceCode}');
      buffer.writeln('Time: $when');
      if (mapsUrl != null) {
        buffer.writeln('Location: $mapsUrl');
      } else {
        buffer.writeln('Location: currently unavailable.');
      }
    }

    final trimmedNote = note?.trim();
    if (trimmedNote != null && trimmedNote.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(_isArabic ? 'ملاحظة: $trimmedNote' : 'Note: $trimmedNote');
    }

    buffer.writeln();
    buffer.writeln(
      _isArabic
          ? 'يرجى التواصل فورًا أو إبلاغ الطوارئ.'
          : 'Please contact immediately or call emergency services.',
    );

    return buffer.toString().trim();
  }

  static String _formatDateTime(int ms) {
    final date = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  static String? _mapsUrl(Accident accident) {
    final lat = accident.lat;
    final lng = accident.lng;
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return 'https://maps.google.com/?q=$lat,$lng';
  }
}
