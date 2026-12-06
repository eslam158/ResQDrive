import 'package:flutter/material.dart';

import '../../data/util/result.dart';
import 'auth_repository.dart';
import 'auth_widgets.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({
    super.key,
    required this.auth,
    required this.isDark,
    required this.isArabic,
    required this.onBackToLogin,
  });

  final AuthRepository auth;
  final bool isDark;
  final bool isArabic;
  final VoidCallback onBackToLogin;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _busy = false;
  bool _consent = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    final confirm = _confirm.text;

    if (!email.contains('@') || password.length < 6) {
      setState(() {
        _info = null;
        _error = authTr(
          widget.isArabic,
          'اكتب إيميل صحيح وكلمة مرور 6 حروف على الأقل.',
          'Enter a valid email and a password of at least 6 characters.',
        );
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _info = null;
        _error = authTr(
          widget.isArabic,
          'كلمتا المرور مش متطابقتين.',
          'The passwords do not match.',
        );
      });
      return;
    }
    if (!_consent) {
      setState(() {
        _info = null;
        _error = authTr(
          widget.isArabic,
          'لازم توافق على إشعار الخصوصية قبل إنشاء الحساب.',
          'You must accept the privacy notice before creating an account.',
        );
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });

    final result = await widget.auth.signUp(
      email,
      password,
      displayName: _name.text.trim().isEmpty ? null : _name.text.trim(),
    );
    if (!mounted) return;

    setState(() {
      _busy = false;
      if (result.isFailure) {
        final error = result.error!;
        if (error.code == ResultErrorCode.authEmailNotConfirmed) {
          _info = authErrorMessage(widget.isArabic, error);
        } else {
          _error = authErrorMessage(widget.isArabic, error);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AuthPalette(widget.isDark);

    return AuthPage(
      isDark: widget.isDark,
      isArabic: widget.isArabic,
      onBack: _busy ? null : widget.onBackToLogin,
      title: authTr(widget.isArabic, 'إنشاء حساب', 'Create account'),
      subtitle: authTr(
        widget.isArabic,
        'حساب واحد يحفظ بياناتك ويرجعها لما تغير الموبايل.',
        'One account keeps your data safe and restores it on a new phone.',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          authErrorBanner(palette, _error),
          if (_info != null) authInfoBanner(palette, _info!),
          TextField(
            controller: _name,
            enabled: !_busy,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            style: TextStyle(color: palette.text),
            decoration: authInputDecoration(
              palette: palette,
              label:
                  authTr(widget.isArabic, 'الاسم (اختياري)', 'Name (optional)'),
              icon: Icons.person_outline_rounded,
            ),
          ),
          const SizedBox(height: 14),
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
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            style: TextStyle(color: palette.text),
            decoration: authInputDecoration(
              palette: palette,
              label: authTr(widget.isArabic, 'كلمة المرور', 'Password'),
              icon: Icons.lock_outline_rounded,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _confirm,
            enabled: !_busy,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _signUp(),
            style: TextStyle(color: palette.text),
            decoration: authInputDecoration(
              palette: palette,
              label: authTr(
                widget.isArabic,
                'تأكيد كلمة المرور',
                'Confirm password',
              ),
              icon: Icons.lock_reset_rounded,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: palette.bg.withValues(
                alpha: palette.isDark ? 0.55 : 0.6,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  authTr(
                    widget.isArabic,
                    'الخصوصية: أرقام هواتف جهات الطوارئ والمواقع وسجل التنبيهات '
                    'تُخزَّن على جهازك وتُنسخ احتياطيًا إلى حسابك السحابي الخاص. '
                    'يمكنك حذف الحساب والبيانات من شاشة الحساب.',
                    'Privacy: emergency phone numbers, locations and alert '
                    'history are stored on this device and backed up to your '
                    'private cloud account. You can delete your account and '
                    'data from the Account screen.',
                  ),
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
                InkWell(
                  onTap: _busy
                      ? null
                      : () => setState(() => _consent = !_consent),
                  borderRadius: BorderRadius.circular(10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: _consent,
                        onChanged: _busy
                            ? null
                            : (value) => setState(
                                  () => _consent = value ?? false,
                                ),
                        activeColor: authGreen,
                        materialTapTargetSize:
                            MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            authTr(
                              widget.isArabic,
                              'أوافق على تخزين هذه البيانات كما هو موضح أعلاه.',
                              'I agree to store this data as described above.',
                            ),
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 12,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: _busy ? null : _signUp,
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
                      authTr(widget.isArabic, 'إنشاء الحساب', 'Create account'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            authTr(
              widget.isArabic,
              'الإنترنت مطلوب لإنشاء الحساب مرة واحدة فقط.',
              'Internet is required once, to create the account.',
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
