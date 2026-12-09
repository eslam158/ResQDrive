import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.isArabic,
    required this.onFinished,
  });

  final bool isArabic;
  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _fadeController;
  late final AnimationController _pulseController;
  Timer? _finishTimer;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _finishTimer = Timer(const Duration(milliseconds: 1850), () {
      if (!mounted) return;
      _fadeController.forward();
    });
    _fadeController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        widget.onFinished();
      }
    });
  }

  @override
  void dispose() {
    _finishTimer?.cancel();
    _introController.dispose();
    _fadeController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    const title = 'Risk Drive';
    final subtitle = widget.isArabic
        ? 'حماية ذكية. استجابة أسرع.'
        : 'Smarter protection. Faster response.';

    return AnimatedBuilder(
      animation: Listenable.merge([
        _introController,
        _fadeController,
        _pulseController,
      ]),
      builder: (context, child) {
        final intro = Curves.easeOutCubic.transform(_introController.value);
        final fade = Curves.easeInCubic.transform(_fadeController.value);
        final pulse = _pulseController.value;

        return Opacity(
          opacity: 1 - fade,
          child: Scaffold(
            backgroundColor: p.bg,
            body: Stack(
              children: [
                Positioned(
                  top: -120,
                  right: widget.isArabic ? -90 : null,
                  left: widget.isArabic ? null : -90,
                  child: Container(
                    width: 260,
                    height: 260,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          p.safe.withValues(alpha: 0.16),
                          p.safe.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: -160,
                  right: widget.isArabic ? null : -110,
                  left: widget.isArabic ? -110 : null,
                  child: Container(
                    width: 320,
                    height: 320,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          p.danger.withValues(alpha: 0.09),
                          p.danger.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                Directionality(
                  textDirection:
                      widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: 0.72 + (0.28 * intro),
                          child: Opacity(
                            opacity: intro,
                            child: SizedBox(
                              width: 172,
                              height: 172,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Transform.scale(
                                    scale: 0.82 + (0.42 * pulse),
                                    child: Container(
                                      width: 138,
                                      height: 138,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: p.safe.withValues(
                                            alpha: 0.34 * (1 - pulse),
                                          ),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 112,
                                    height: 112,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          p.safe,
                                          p.safe.withValues(alpha: 0.78),
                                        ],
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: p.safe.withValues(
                                            alpha: 0.28,
                                          ),
                                          blurRadius: 32,
                                          spreadRadius: 2,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.shield_rounded,
                                      size: 62,
                                      color: p.onSafe,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Transform.translate(
                          offset: Offset(0, 18 * (1 - intro)),
                          child: Opacity(
                            opacity: intro,
                            child: Column(
                              children: [
                                Text(
                                  title,
                                  style: TextStyle(
                                    color: p.text,
                                    fontFamily: kFontFamily,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: widget.isArabic ? 0 : 0.2,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  subtitle,
                                  style: TextStyle(
                                    color: p.textMuted,
                                    fontFamily: kFontFamily,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
