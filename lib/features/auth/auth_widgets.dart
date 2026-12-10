import 'package:material_ui/material_ui.dart';

import '../../data/util/result.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_widgets.dart';
import '../../widgets/app_logo.dart';

/// Legacy constants kept for existing call sites. They point at the dark
/// palette's accents; prefer `AuthPalette.safe` / `AuthPalette.danger`, which
/// follow the active light/dark mode.
const Color authGreen = Color(0xFF3DDC97);
const Color authRed = Color(0xFFFF6B6B);

String authTr(bool isArabic, String ar, String en) => isArabic ? ar : en;

/// Theme-aware colours for the auth screens (backed by [AppPalette]).
class AuthPalette {
  const AuthPalette(this.isDark);

  final bool isDark;

  AppPalette get _p => AppPalette.byMode(isDark);

  Color get bg => _p.bg;
  Color get card => _p.surface;
  Color get field => _p.surfaceRaised;
  Color get text => _p.text;
  Color get muted => _p.textMuted;
  Color get border => _p.border;
  Color get safe => _p.safe;
  Color get onSafe => _p.onSafe;
  Color get danger => _p.danger;
  Color get safeSoft => _p.safeSoft;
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
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppPalette.byMode(isDark).heroA.withValues(alpha: 0.9),
                palette.bg,
              ],
              begin: Alignment.topCenter,
              end: const Alignment(0, -0.2),
            ),
          ),
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (onBack != null) ...[
                            _AuthBackButton(
                              tooltip: authTr(isArabic, 'رجوع', 'Back'),
                              onPressed: onBack!,
                              palette: AppPalette.byMode(isDark),
                            ),
                            const SizedBox(width: 12),
                          ],
                          const AppLogo(size: 40),
                          const SizedBox(width: 10),
                          Text(
                            'ResQDrive',
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(
                        title,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 14,
                          height: 1.55,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppCard(
                        padding: const EdgeInsets.all(18),
                        child: child,
                      ),
                    ],
                  ),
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
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.tile),
        borderSide: BorderSide(color: color, width: width),
      );

  return InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: palette.muted),
    floatingLabelStyle: TextStyle(color: palette.safe),
    prefixIcon: icon == null ? null : Icon(icon, color: palette.muted),
    filled: true,
    fillColor: palette.field,
    border: border(palette.border),
    enabledBorder: border(palette.border),
    focusedBorder: border(palette.safe, 1.6),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
  );
}

Widget authErrorBanner(AuthPalette palette, String? message) {
  if (message == null || message.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: AppBanner(
      icon: Icons.error_outline_rounded,
      color: palette.danger,
      text: message,
    ),
  );
}

Widget authInfoBanner(AuthPalette palette, String message) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: AppBanner(
      icon: Icons.check_circle_outline_rounded,
      color: palette.safe,
      text: message,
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

class _AuthBackButton extends StatelessWidget {
  const _AuthBackButton({
    required this.tooltip,
    required this.onPressed,
    required this.palette,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    // Mirrors automatically in RTL via the directional icon.
    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.surface,
        shape: CircleBorder(side: BorderSide(color: palette.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.arrow_forward_rounded
                  : Icons.arrow_back_rounded,
              size: 20,
              color: palette.text,
            ),
          ),
        ),
      ),
    );
  }
}
