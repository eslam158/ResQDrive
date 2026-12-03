part of '../main.dart';

extension _HistoryScreenExtension on _MainScreenState {
  Widget historyScreen() {
    final local = widget.localData;
    // History boxes open after the first frame; until then show zeros rather
    // than touching a closed Hive box.
    final summary = local != null && local.historyReady
        ? local.trips.summary()
        : null;
    final trips =
        local != null && local.historyReady ? local.trips.all() : const <Trip>[];
    final accidents = local != null && local.historyReady
        ? local.accidents.all()
        : const <Accident>[];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          pageTitle(
            tr('سجل الرحلات', 'Trip History'),
            tr(
              'عرض الرحلات والحوادث السابقة',
              'View previous trips and accidents',
            ),
          ),

          const SizedBox(height: 25),

          // Summary cards
          Row(
            children: [
              Expanded(
                child: _historySummaryCard(
                  icon: Icons.directions_car_rounded,
                  title: tr('الرحلات', 'Trips'),
                  value: '${summary?.tripCount ?? 0}',
                  color: _MainScreenState.green,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _historySummaryCard(
                  icon: Icons.warning_amber_rounded,
                  title: tr('الحوادث', 'Accidents'),
                  value: '${summary?.accidentCount ?? 0}',
                  color: _MainScreenState.orange,
                ),
              ),
            ],
          ),

          const SizedBox(height: 25),

          Text(
            tr('ملخص النشاط', 'Activity Summary'),
            style: TextStyle(
              color: textColor,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 14),

          infoCard(
            Icons.directions_car_rounded,
            tr('آخر رحلة', 'Last Trip'),
            summary?.lastTrip == null
                ? tr('لا توجد رحلات مسجلة', 'No trips recorded')
                : '${_formatDateTime(summary!.lastTrip!.startedAt)} · '
                    '${_historyTripStatus(summary.lastTrip!.status)}',
            _MainScreenState.green,
          ),

          const SizedBox(height: 14),

          infoCard(
            Icons.warning_amber_rounded,
            tr('الحوادث المسجلة', 'Recorded Accidents'),
            '${summary?.accidentCount ?? 0}',
            _MainScreenState.orange,
          ),

          const SizedBox(height: 14),

          infoCard(
            Icons.calendar_today_rounded,
            tr('تاريخ آخر رحلة', 'Last Trip Date'),
            summary?.lastTripAt == null
                ? '--/--/----'
                : _formatDateTime(summary!.lastTripAt!),
            _MainScreenState.green,
          ),

          const SizedBox(height: 28),

          Text(
            tr('الرحلات السابقة', 'Previous Trips'),
            style: TextStyle(
              color: textColor,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 14),

          // Trip records
          if (trips.isEmpty)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOut,
              builder: (context, value, child) {
                return Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, 15 * (1 - value)),
                    child: child,
                  ),
                );
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 30,
                  horizontal: 20,
                ),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: mutedColor.withValues(alpha: 0.15),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 75,
                      height: 75,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: mutedColor.withValues(alpha: 0.10),
                      ),
                      child: Icon(
                        Icons.history_rounded,
                        size: 38,
                        color: mutedColor,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      tr('لا توجد رحلات حتى الآن', 'No Trips Yet'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'ستظهر تفاصيل رحلاتك هنا بعد تسجيلها في التطبيق.',
                        'Your trip details will appear here once they are recorded.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: mutedColor,
                        fontSize: 12,
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Column(
              children: [
                for (final trip in trips.take(20)) _historyTripCard(trip),
              ],
            ),

          const SizedBox(height: 28),

          Text(
            tr('الحوادث السابقة', 'Previous Accidents'),
            style: TextStyle(
              color: textColor,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
          ),

          const SizedBox(height: 14),

          if (accidents.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: mutedColor.withValues(alpha: 0.15),
                ),
              ),
              child: Text(
                tr('لا توجد حوادث مسجلة', 'No accidents recorded'),
                style: TextStyle(color: mutedColor, fontSize: 13),
              ),
            )
          else
            Column(
              children: [
                for (final accident in accidents.take(20))
                  _historyAccidentCard(accident),
              ],
            ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _historySummaryCard({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: color.withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              icon,
              color: color,
              size: 23,
            ),
          ),
          const SizedBox(height: 15),
          Text(
            value,
            style: TextStyle(
              color: textColor,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: TextStyle(
              color: mutedColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String _historyTripStatus(TripStatus status) {
    switch (status) {
      case TripStatus.active:
        return tr('نشطة', 'Active');
      case TripStatus.completed:
        return tr('مكتملة', 'Completed');
      case TripStatus.interrupted:
        return tr('متقطعة', 'Interrupted');
      case TripStatus.unknown:
        return tr('غير معروفة', 'Unknown');
    }
  }

  String _historyAccidentStatus(AccidentStatus status) {
    switch (status) {
      case AccidentStatus.loggedOnly:
        return tr('مسجلة فقط', 'Logged only');
      case AccidentStatus.detected:
        return tr('مكتشفة', 'Detected');
      case AccidentStatus.countdown:
        return tr('عد تنازلي', 'Countdown');
      case AccidentStatus.cancelled:
        return tr('ملغاة', 'Cancelled');
      case AccidentStatus.alertTriggered:
        return tr('تم التنبيه', 'Alert triggered');
      case AccidentStatus.resolved:
        return tr('تم الحل', 'Resolved');
      case AccidentStatus.expired:
        return tr('منتهية', 'Expired');
      case AccidentStatus.unknown:
        return tr('غير معروفة', 'Unknown');
    }
  }

  String _historyAlertSummary(AlertSummary summary) {
    switch (summary) {
      case AlertSummary.pending:
        return tr('التنبيهات قيد الانتظار', 'Alerts pending');
      case AlertSummary.partial:
        return tr('إرسال جزئي', 'Alerts partial');
      case AlertSummary.sent:
        return tr('تم إرسال التنبيهات', 'Alerts sent');
      case AlertSummary.failed:
        return tr('فشل إرسال التنبيهات', 'Alerts failed');
      case AlertSummary.none:
        return tr('لا توجد تنبيهات', 'No alerts');
    }
  }

  Widget _historyTripCard(Trip trip) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: mutedColor.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: _MainScreenState.green.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.directions_car_rounded,
              color: _MainScreenState.green,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatDateTime(trip.startedAt),
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _historyTripStatus(trip.status),
                  style: TextStyle(color: mutedColor, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyAccidentCard(Accident accident) {
    final isTest = accident.detectionSource == DetectionSource.testButton;
    final statusColor = accident.status == AccidentStatus.cancelled
        ? mutedColor
        : _MainScreenState.orange;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: statusColor.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.warning_amber_rounded,
              color: statusColor,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatDateTime(accident.detectedAt),
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_historyAccidentStatus(accident.status)} · '
                  '${_historyAlertSummary(accident.alertSummary)}',
                  style: TextStyle(color: mutedColor, fontSize: 12.5),
                ),
                if (isTest) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'اختبار محاكاة — لم يتم إرسال SMS',
                      'Simulated test — no SMS sent',
                    ),
                    style: const TextStyle(
                      color: _MainScreenState.orange,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
