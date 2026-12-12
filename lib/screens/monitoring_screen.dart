part of '../main.dart';

extension _MonitoringScreenExtension on _MainScreenState {
  Widget monitoringScreen() {
    final accelOk = _nativeStatus['hasAccelerometer'] == true;
    final gyroOk = _nativeStatus['hasGyroscope'] == true;
    final modelOk = _nativeStatus['modelReady'] == true;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          pageTitle(
            tr('مراقبة القيادة', 'Driving monitoring'),
            tr(
              'متابعة حالة النظام أثناء القيادة',
              'Follow system status while you drive',
            ),
          ),
          const SizedBox(height: 22),

          // Sensors
          SectionHeader(tr('حالة المستشعرات', 'Sensor status')),
          LayoutBuilder(
            builder: (context, constraints) {
              final accelerometer = infoCard(
                Icons.vibration_rounded,
                tr('مقياس التسارع', 'Accelerometer'),
                accelOk ? tr('جاهز', 'Ready') : tr('غير متاح', 'Unavailable'),
                accelOk ? p.safe : p.warn,
              );
              final gyroscope = infoCard(
                Icons.rotate_90_degrees_ccw_rounded,
                tr('الجيروسكوب', 'Gyroscope'),
                gyroOk ? tr('جاهز', 'Ready') : tr('غير متاح', 'Unavailable'),
                gyroOk ? p.safe : p.warn,
              );

              if (constraints.maxWidth < 480) {
                return Column(
                  children: [
                    accelerometer,
                    const SizedBox(height: 12),
                    gyroscope,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: accelerometer),
                  const SizedBox(width: 12),
                  Expanded(child: gyroscope),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          infoCard(
            Icons.location_on_rounded,
            'GPS',
            hasGpsFix
                ? tr('الموقع متاح', 'Location available')
                : (_nativeStatus['gpsEnabled'] == true
                    ? tr('بانتظار أول تحديد', 'Waiting for a fix')
                    : tr('غير متصل', 'Not connected')),
            hasGpsFix ? p.safe : p.warn,
          ),
          if (hasGpsFix) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final lat = lastLat;
                  final lng = lastLng;
                  if (lat == null || lng == null) return;
                  final opened = await _launchMapsLocation(lat, lng);
                  if (!opened && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(tr(
                          'تعذر فتح الموقع في الخرائط.',
                          'Could not open the location in Maps.',
                        )),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.map_outlined),
                label: Text(tr('فتح الموقع في الخرائط', 'Open Location in Maps')),
              ),
            ),
          ],
          const SizedBox(height: 12),
          infoCard(
            Icons.speed_rounded,
            tr('السرعة الحالية', 'Current speed'),
            '${currentSpeedKmh.toStringAsFixed(0)} km/h',
            p.safe,
          ),
          const SizedBox(height: 12),
          infoCard(
            Icons.memory_rounded,
            tr('نموذج الذكاء الاصطناعي', 'AI model'),
            modelOk
                ? (lastPredictionLabel ?? tr('جاهز', 'Ready'))
                : (_nativeStatus['modelError'] != null
                    ? tr('خطأ في تحميل النموذج', 'Model failed to load')
                    : tr('غير محمّل', 'Not loaded')),
            modelOk ? p.safe : p.warn,
          ),

          const SizedBox(height: 26),

          // Accident test
          SectionHeader(tr('اختبار النظام', 'System test')),
          AppCard(
            onTap: () => unawaited(startAccidentAlert()),
            padding: const EdgeInsets.all(16),
            radius: AppRadius.card - 4,
            color: p.dangerSoft,
            borderColor: p.danger.withValues(alpha: 0.30),
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.warning_amber_rounded,
                  color: p.danger,
                  size: 50,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('اختبار تنبيه الحادث', 'Test accident alert'),
                        style: TextStyle(
                          color: p.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(
                          'اختبار محاكاة للتنبيه والعد التنازلي',
                          'Simulated alert and countdown test',
                        ),
                        style: TextStyle(color: p.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Icon(
                  widget.isArabic
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  color: p.danger,
                  size: 24,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: p.textMuted, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(
                    'محاكاة: يشغل العد التنازلي لحادث تجريبي. '
                        'لا يتم إرسال رسائل SMS حقيقية.',
                    'Simulated: runs the countdown for a test accident. '
                        'No real SMS is sent.',
                  ),
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
