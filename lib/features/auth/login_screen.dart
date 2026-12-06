import 'package:flutter/material.dart';

import 'auth_repository.dart';
import 'auth_widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.isDark,
    required this.isArabic,
    required this.onCreateAccount,
    this.onBack,
  });

  final AuthRepository auth;
  final bool isDark;
  final bool isArabic;
  final VoidCallback onCreateAccount;

  /// Optional back action used by the offline-owner Home banner.
  final VoidCallback? onBack;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _busy = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;

    if (!email.contains('@') || password.isEmpty) {
      setState(() {
        _info = null;
        _error = authTr(
          widget.isArabic,
          'اكتب إيميل صحيح وكلمة المرور.',
          'Enter a valid email and password.',
        );
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });

    final result = await widget.auth.signIn(email, password);
    if (!mounted) return;

    setState(() {
      _busy = false;
      if (result.isFailure) {
        _error = authErrorMessage(widget.isArabic, result.error!);
      }
    });
  }

  Future<void> _forgotPassword() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() {
        _info = null;
        _error = authTr(
          widget.isArabic,
          'اكتب إيميلك الأول عشان نبعت رابط الاستعادة.',
          'Enter your email first so we can send the reset link.',
        );
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });

    final result = await widget.auth.sendPasswordReset(email);
    if (!mounted) return;

    setState(() {
      _busy = false;
      if (result.isFailure) {
        _error = authErrorMessage(widget.isArabic, result.error!);
      } else {
        _info = authTr(
          widget.isArabic,
          'بعتنالك رابط استعادة كلمة المرور على الإيميل.',
          'We sent a password reset link to your email.',
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AuthPalette(widget.isDark);

    return AuthPage(
      isDark: widget.isDark,
      isArabic: widget.isArabic,
      onBack: widget.onBack,
      title: authTr(widget.isArabic, 'تسجيل الدخول', 'Log in'),
      subtitle: authTr(
        widget.isArabic,
        'سجل الدخول عشان ترجع بياناتك على أي موبايل.',
        'Log in to bring your data back on any phone.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          authErrorBanner(palette, _error),
          if (_info != null) authInfoBanner(palette, _info!),
          TextField(
            controller: _email,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            style: TextStyle(color: palette.text),
            decoration: authInputDecoration(
              palette: palette,
              label: authTr(widget.isArabic, 'الإيميل', 'Email'),
              icon: Icons.mail_outline_rounded,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _password,
            enabled: !_busy,
            obscureText: true,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            style: TextStyle(color: palette.text),
            onSubmitted: (_) => _signIn(),
            decoration: authInputDecoration(
              palette: palette,
              label: authTr(widget.isArabic, 'كلمة المرور', 'Password'),
              icon: Icons.lock_outline_rounded,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _busy ? null : _forgotPassword,
              child: Text(
                authTr(
                    widget.isArabic, 'نسيت كلمة المرور؟', 'Forgot password?'),
                style: const TextStyle(
                  color: authGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _busy ? null : _signIn,
              style: ElevatedButton.styleFrom(
                backgroundColor: authGreen,
                foregroundColor: Colors.white,
                disabledBackgroundColor: authGreen.withValues(alpha: 0.45),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      authTr(widget.isArabic, 'دخول', 'Log in'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                authTr(widget.isArabic, 'معندكش حساب؟', 'No account yet?'),
                style: TextStyle(color: palette.muted, fontSize: 13),
              ),
              TextButton(
                onPressed: _busy ? null : widget.onCreateAccount,
                child: Text(
                  authTr(widget.isArabic, 'إنشاء حساب', 'Sign up'),
                  style: const TextStyle(
                    color: authGreen,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Text(
            authTr(
              widget.isArabic,
              'الإنترنت مطلوب للتسجيل والدخول فقط. باقي التطبيق شغال Offline.',
              'Internet is needed only for sign up / log in. The rest works offline.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.muted,
              fontSize: 11.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
