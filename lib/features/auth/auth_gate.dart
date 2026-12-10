import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/repositories/local_data.dart';
import 'auth_repository.dart';
import 'auth_user.dart';
import 'auth_widgets.dart';
import 'login_screen.dart';
import 'sign_up_screen.dart';

/// App-start gate (docs/04 §8):
/// * cached session → [authenticatedBuilder] (Home), even offline;
/// * no session + local data owned by a previous session → Home with a
///   "Sign in to sync" banner, so emergency protection is never blocked by
///   auth;
/// * otherwise → Log in / Sign up (internet needed once).
///
/// It never performs network work; [AuthRepository.currentUser] is synchronous.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.auth,
    required this.localData,
    required this.isDark,
    required this.isArabic,
    required this.authenticatedBuilder,
  });

  final AuthRepository auth;
  final LocalData localData;
  final bool isDark;
  final bool isArabic;

  /// The first argument is `null` in offline-owner mode (Home without a
  /// session). The second callback asks the gate to show the login screen.
  final Widget Function(AppUser? user, VoidCallback signIn)
      authenticatedBuilder;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<AppUser?>? _subscription;
  AppUser? _user;
  bool _showSignUp = false;
  bool _showLogin = false;

  /// True when this phone has data from a previous session but no session now.
  bool get _offlineOwner =>
      widget.localData.ownerUserId != null && _user == null;

  @override
  void initState() {
    super.initState();
    _user = widget.auth.currentUser;
    _listen();
  }

  @override
  void didUpdateWidget(AuthGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth != widget.auth) {
      _subscription?.cancel();
      _user = widget.auth.currentUser;
      _listen();
    }
  }

  void _listen() {
    _subscription = widget.auth.authChanges().listen((user) {
      if (!mounted) return;
      setState(() {
        _user = user;
        if (user != null) {
          _showSignUp = false;
          _showLogin = false;
        }
      });
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _openLogin() {
    if (_showLogin) return;
    setState(() {
      _showLogin = true;
      _showSignUp = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user != null) {
      return widget.authenticatedBuilder(user, () {});
    }

    if (_showSignUp) {
      return SignUpScreen(
        auth: widget.auth,
        isDark: widget.isDark,
        isArabic: widget.isArabic,
        onBackToLogin: () => setState(() => _showSignUp = false),
      );
    }

    if (_showLogin) {
      return LoginScreen(
        auth: widget.auth,
        isDark: widget.isDark,
        isArabic: widget.isArabic,
        onBack: () => setState(() => _showLogin = false),
        onCreateAccount: () => setState(() => _showSignUp = true),
      );
    }

    if (_offlineOwner) {
      return ColoredBox(
        color: AuthPalette(widget.isDark).bg,
        child: Column(
        children: [
          _SignInToSyncBanner(
            isDark: widget.isDark,
            isArabic: widget.isArabic,
            onSignIn: _openLogin,
          ),
          Expanded(
            // The banner already consumed the status bar inset.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: widget.authenticatedBuilder(null, _openLogin),
            ),
          ),
        ],
      ),
      );
    }

    return LoginScreen(
      auth: widget.auth,
      isDark: widget.isDark,
      isArabic: widget.isArabic,
      onCreateAccount: () => setState(() => _showSignUp = true),
    );
  }
}

class _SignInToSyncBanner extends StatelessWidget {
  const _SignInToSyncBanner({
    required this.isDark,
    required this.isArabic,
    required this.onSignIn,
  });

  final bool isDark;
  final bool isArabic;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final palette = AuthPalette(isDark);

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Material(
        // safeSoft is translucent: blend it over the opaque page colour so it
        // reads correctly in both light and dark mode.
        color: Color.alphaBlend(palette.safeSoft, palette.bg),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            child: Row(
              children: [
                Icon(Icons.cloud_off_rounded, color: palette.safe, size: 20),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    authTr(
                      isArabic,
                      'سجّل الدخول للمزامنة. الحماية شغالة بدون حساب.',
                      'Sign in to sync. Emergency protection still works '
                          'without an account.',
                    ),
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onSignIn,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.safe,
                    minimumSize: const Size(0, 36),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  child: Text(authTr(isArabic, 'دخول', 'Sign in')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
