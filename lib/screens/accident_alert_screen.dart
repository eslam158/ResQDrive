part of '../main.dart';

extension _AccidentAlertScreenExtension on _MainScreenState {
  /// Full-screen takeover shown while the crash countdown runs.
  Widget accidentAlertScreen() {
    final total = countdownSeconds < 1 ? 1 : countdownSeconds;
    final progress = (alertSeconds / total).clamp(0.0, 1.0).toDouble();

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.alertA, p.alertB],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  children: [
                    const Spacer(),
                    if (isSimulatedTest) ...[
                      StatusPill(
                        label: tr(
                          'محاكاة — لن يتم إرسال SMS',
                          'Simulated — no SMS is sent',
                        ),
                        color: p.warn,
                        icon: Icons.science_outlined,
                      ),
                      const SizedBox(height: 18),
                    ],
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.8, end: 1.0),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutBack,
                      builder: (context, scale, child) {
                        return Transform.scale(scale: scale, child: child);
                      },
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: p.dangerSoft,
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(
                            color: p.danger.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: p.danger,
                          size: 40,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        tr(
                          'تم اكتشاف حادث محتمل!',
                          'Possible accident detected!',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('هل أنت بخير؟', 'Are you OK?'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.danger,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr(
                        'يرجى تأكيد حالتك قبل انتهاء الوقت',
                        'Please confirm you are safe before time runs out',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Semantics(
                      liveRegion: true,
                      label: tr(
                        'الوقت المتبقي $alertSeconds ثانية',
                        '$alertSeconds seconds remaining',
                      ),
                      child: ExcludeSemantics(
                        child: CountdownRing(
                          progress: progress,
                          color: p.danger,
                          size: 216,
                          strokeWidth: 13,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                tr('الوقت المتبقي', 'Time left'),
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '$alertSeconds',
                                style: TextStyle(
                                  color: p.text,
                                  fontSize: 70,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Text(
                                tr('ثانية', 'seconds'),
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      tr(
                        'عند انتهاء العد التنازلي، سيتم الانتقال إلى شاشة الطوارئ.',
                        'When the countdown ends, the emergency screen opens.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 60,
                      child: ElevatedButton.icon(
                        onPressed: cancelAlert,
                        icon: const Icon(
                          Icons.check_circle_outline_rounded,
                          size: 24,
                        ),
                        label: Text(
                          tr('أنا بخير', 'I am OK'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: p.safe,
                          foregroundColor: p.onSafe,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(confirmHelp()),
                        icon: const Icon(Icons.emergency_rounded),
                        label: Text(
                          tr('أحتاج المساعدة الآن', 'I need help now'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                          side: BorderSide(
                            color: p.danger.withValues(alpha: 0.55),
                            width: 1.4,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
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
  }
}
