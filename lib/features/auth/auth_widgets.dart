import 'package:flutter/material.dart';

import '../../data/util/result.dart';

const Color authGreen = Color(0xFF16A36A);
const Color authRed = Color(0xFFF04438);

String authTr(bool isArabic, String ar, String en) => isArabic ? ar : en;

/// Colors copied from the existing app (no restyling of other screens).
class AuthPalette {
  const AuthPalette(this.isDark);

  final bool isDark;

  Color get bg => isDark ? const Color(0xFF101827) : const Color(0xFFF5F7FA);

  Color get card => isDark ? const Color(0xFF1D2939) : Colors.white;

  Color get text => isDark ? const Color(0xFFF5F7FA) : const Color(0xFF101827);

  Color get muted => isDark ? const Color(0xFF98A2B3) : const Color(0xFF667085);

  Color get border =>
      isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE4E7EC);
}

class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.title,
    required this.subtitle,
    required this.child,
    this.onBack,
  });

  final bool isDark;
  final bool isArabic;
  final String title;
  final String subtitle;
  final Widget child;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final palette = AuthPalette(isDark);

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: palette.bg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onBack != null)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: IconButton(
                          onPressed: onBack,
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: palette.text,
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: authGreen.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.directions_car_rounded,
                            color: authGreen,
                            size: 29,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Risk Drive',
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    Text(
                      title,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: palette.card,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: palette.border),
                      ),
                      child: child,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

InputDecoration authInputDecoration({
  required AuthPalette palette,
  required String label,
  IconData? icon,
}) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color),
      );

  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: palette.muted),
    prefixIcon: icon == null ? null : Icon(icon, color: palette.muted),
    filled: true,
    fillColor: palette.bg.withValues(alpha: palette.isDark ? 0.55 : 0.6),
    border: border(palette.border),
    enabledBorder: border(palette.border),
    focusedBorder: border(authGreen),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
  );
}

Widget authErrorBanner(AuthPalette palette, String? message) {
  if (message == null || message.isEmpty) return const SizedBox.shrink();
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: authRed.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: authRed.withValues(alpha: 0.30)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline_rounded, color: authRed, size: 19),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              color: authRed,
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget authInfoBanner(AuthPalette palette, String message) {
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: authGreen.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: authGreen.withValues(alpha: 0.30)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.check_circle_outline_rounded,
            color: authGreen, size: 19),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              color: authGreen,
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// User-facing text for an auth failure. Never displays provider messages.
String authErrorMessage(bool isArabic, ResultError error) {
  switch (error.code) {
    case ResultErrorCode.authOffline:
      return authTr(
        isArabic,
        'الإنترنت مطلوب. اتصل بالشبكة وحاول تاني.',
        'Internet is required. Connect and try again.',
      );
    case ResultErrorCode.authInvalidCredentials:
      return authTr(
        isArabic,
        'الإيميل أو كلمة المرور غلط.',
        'The email or password is incorrect.',
      );
    case ResultErrorCode.authEmailInUse:
      return authTr(
        isArabic,
        'فيه حساب بالفعل بنفس الإيميل ده.',
        'An account with this email already exists.',
      );
    case ResultErrorCode.authWeakPassword:
      return authTr(
        isArabic,
        'اختار كلمة مرور أقوى (6 حروف على الأقل).',
        'Choose a stronger password (at least 6 characters).',
      );
    case ResultErrorCode.authEmailNotConfirmed:
      return authTr(
        isArabic,
        'افتح الإيميل وأكد الحساب، وبعدين سجل الدخول.',
        'Check your email to confirm the account, then log in.',
      );
    case ResultErrorCode.authUnauthorized:
      return authTr(
        isArabic,
        'جلستك انتهت. سجل الدخول تاني.',
        'Your session is no longer valid. Please log in again.',
      );
    case ResultErrorCode.authConfiguration:
      return authTr(
        isArabic,
        'إعدادات السحابة ناقصة. أضف env.json وأعد تشغيل التطبيق.',
        'Cloud sign-in is not configured. Add env.json and restart the app.',
      );
    case ResultErrorCode.authUnsyncedData:
      return authTr(
        isArabic,
        'فيه بيانات محلية لسه ما اتزامنتش وممكن تضيع.',
        'Some local data has not been synced yet and may be lost.',
      );
    case ResultErrorCode.authUnknown:
      return authTr(
        isArabic,
        'حصل خطأ. حاول تاني.',
        'Something went wrong. Please try again.',
      );
    case ResultErrorCode.invalidName:
    case ResultErrorCode.invalidPhone:
    case ResultErrorCode.duplicatePhone:
    case ResultErrorCode.maxActiveContacts:
    case ResultErrorCode.notFound:
    case ResultErrorCode.invalidState:
    case ResultErrorCode.invalidInput:
      return error.message;
  }
}
