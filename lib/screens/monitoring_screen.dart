part of '../main.dart';

extension _MonitoringScreenExtension on _MainScreenState {
  Widget _permissionTile(
    String key,
    IconData icon,
    String title,
    String why,
  ) {
    final granted = _permissions[key] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        onTap: granted ? null : () => unawaited(_fixPermission(key)),
        padding: const EdgeInsets.all(14),
        radius: AppRadius.card - 4,
        child: Row(
          children: [
            IconBadge(icon: icon, color: granted ? p.safe : p.warn, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: p.text,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    why,
                    style: TextStyle(
                      color: p.textMuted,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (granted)
              Icon(Icons.check_circle_rounded, color: p.safe, size: 24)
            else
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: p.warn.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  tr('تفعيل', 'Enable'),
                  style: TextStyle(
                    color: p.warn,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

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

          // Permissions (tap one that is off to enable it)
          if (_permissions.isNotEmpty) ...[
            SectionHeader(tr('الأذونات', 'Permissions')),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _permissions.values.every((granted) => granted)
                    ? tr('كل الأذونات مفعّلة.', 'All permissions are enabled.')
                    : tr(
                        'بعض الأذونات غير مفعّلة. اضغط على أي إذن لتفعيله.',
                        'Some permissions are off. Tap one to enable it.',
                      ),
                style: TextStyle(color: p.textMuted, fontSize: 12.5, height: 1.5),
              ),
            ),
            _permissionTile(
              'location',
              Icons.location_on_rounded,
              tr('الموقع', 'Location'),
              tr('لقياس السرعة وتحديد مكان الحادث',
                  'To measure speed and locate an accident'),
            ),
            _permissionTile(
              'backgroundLocation',
              Icons.my_location_rounded,
              tr('الموقع طوال الوقت', 'Location all the time'),
              tr('لتستمر المراقبة والتطبيق مغلق',
                  'So monitoring keeps working when the app is closed'),
            ),
            _permissionTile(
              'activityRecognition',
              Icons.directions_car_rounded,
              tr('التعرف على النشاط', 'Activity recognition'),
              tr('لمعرفة أنك داخل مركبة وتوفير البطارية',
                  'Detects when you are in a vehicle to save battery'),
            ),
            _permissionTile(
              'notifications',
              Icons.notifications_active_rounded,
              tr('الإشعارات', 'Notifications'),
              tr('لعرض حالة المراقبة والتنبيهات',
                  'To show monitoring status and alerts'),
            ),
            _permissionTile(
              'call',
              Icons.call_rounded,
              tr('الاتصال', 'Phone calls'),
              tr('للاتصال بالطوارئ بعد الحادث',
                  'To call emergency services after a crash'),
            ),
            const SizedBox(height: 14),
          ],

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
                    : tr('غير متصل', 'Unavailable')),
            hasGpsFix ? p.safe : p.warn,
          ),
          if (hasGpsFix) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _openMapLocation(lastLat, lastLng),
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
            !isMonitoring
                ? tr('يعمل عند بدء المراقبة', 'Starts with monitoring')
                : modelOk
                    ? (lastPredictionLabel ?? tr('جاهز', 'Ready'))
                    : (_nativeStatus['modelError'] != null
                        ? tr('خطأ في تحميل النموذج', 'Model failed to load')
                        : tr('جارٍ التحميل', 'Loading')),
            !isMonitoring ? p.textMuted : (modelOk ? p.safe : p.warn),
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
