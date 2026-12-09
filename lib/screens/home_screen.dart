part of '../main.dart';

extension _HomeScreenExtension on _MainScreenState {
  Widget homeScreen() {
    final name = widget.localData?.settings.current.userDisplayName?.trim();
    final hasName = name != null && name.isNotEmpty;
    final contactCount = widget.localData?.contacts.activeOrdered().length;

    final gpsColor = hasGpsFix ? p.safe : p.warn;
    final gpsLabel = hasGpsFix
        ? tr('متصل', 'Connected')
        : (_nativeStatus['gpsEnabled'] == true
            ? tr('يبحث عن إشارة', 'Searching')
            : tr('غير متصل', 'Not connected'));

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Greeting
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) {
              return Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, 16 * (1 - value)),
                  child: child,
                ),
              );
            },
            child: pageTitle(
              hasName
                  ? tr('مرحباً، $name', 'Welcome, $name')
                  : tr('مرحباً', 'Welcome'),
              tr('رحلتك بأمان تبدأ من هنا', 'Your safe journey starts here'),
            ),
          ),

          const SizedBox(height: 22),

          // Protection hero card
          AppCard(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
            gradient: LinearGradient(
              colors: [p.heroA, p.heroB],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderColor:
                isMonitoring ? p.safe.withValues(alpha: 0.35) : p.border,
            glow: isMonitoring ? p.safe : null,
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: isMonitoring
                        ? StatusPill(
                            key: const ValueKey('live'),
                            label: tr('مباشر', 'LIVE'),
                            color: p.safe,
                            dot: true,
                          )
                        : StatusPill(
                            key: const ValueKey('idle'),
                            label: tr('متوقف', 'OFF'),
                            color: p.textMuted,
                            dot: true,
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                ShieldPulse(active: isMonitoring, color: p.safe, size: 176),
                const SizedBox(height: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (child, animation) {
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.2),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: Text(
                    isMonitoring
                        ? tr('المراقبة نشطة', 'Monitoring active')
                        : tr('المراقبة متوقفة', 'Monitoring stopped'),
                    key: ValueKey(isMonitoring),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isMonitoring
                      ? tr(
                          'النظام يتابع حالة رحلتك حالياً',
                          'Your trip is being monitored right now',
                        )
                      : tr(
                          'ابدأ المراقبة لمتابعة حالة رحلتك',
                          'Start monitoring to follow your trip',
                        ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: isMonitoring
                      ? OutlinedButton.icon(
                          onPressed: toggleMonitoring,
                          icon: const Icon(Icons.stop_rounded),
                          label: Text(tr('إيقاف المراقبة', 'Stop monitoring')),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.text,
                            side: BorderSide(
                              color: p.safe.withValues(alpha: 0.55),
                              width: 1.4,
                            ),
                          ),
                        )
                      : ElevatedButton.icon(
                          onPressed: toggleMonitoring,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(tr('بدء المراقبة', 'Start monitoring')),
                        ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),

          // Trip information
          SectionHeader(tr('معلومات الرحلة', 'Trip information')),
          Row(
            children: [
              Expanded(
                child: infoCard(
                  Icons.speed_rounded,
                  tr('السرعة', 'Speed'),
                  '${currentSpeedKmh.toStringAsFixed(0)} km/h',
                  p.safe,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: infoCard(
                  Icons.location_on_rounded,
                  'GPS',
                  gpsLabel,
                  gpsColor,
                ),
              ),
            ],
          ),

          const SizedBox(height: 26),

          // Quick actions
          SectionHeader(tr('اختصارات سريعة', 'Quick actions')),
          quickButton(
            Icons.monitor_heart_outlined,
            tr('المراقبة', 'Monitoring'),
            () => changeTab(1),
            subtitle: tr(
              'حالة المستشعرات واختبار النظام',
              'Sensor status and system test',
            ),
          ),
          const SizedBox(height: 12),
          quickButton(
            Icons.people_alt_outlined,
            tr('جهات اتصال الطوارئ', 'Emergency contacts'),
            () {
              final local = widget.localData;
              if (local == null) {
                changeTab(3);
                return;
              }
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EmergencyContactsScreen(
                    localData: local,
                    isDark: widget.isDark,
                    isArabic: widget.isArabic,
                  ),
                ),
              );
            },
            subtitle: contactCount == null
                ? null
                : (contactCount == 0
                    ? tr('أضف جهة اتصال واحدة على الأقل',
                        'Add at least one contact')
                    : tr('$contactCount جهة نشطة', '$contactCount active')),
            color: (contactCount ?? 1) == 0 ? p.warn : p.safe,
          ),
        ],
      ),
    );
  }
}
