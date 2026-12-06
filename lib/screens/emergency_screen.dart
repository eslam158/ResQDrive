part of '../main.dart';

extension _EmergencyScreenExtension on _MainScreenState {
  Widget emergencyScreen() {
    final local = widget.localData;
    final state = _emergencyState;
    final phase = state.phase;
    final accident = state.accident;
    final activeContacts =
        local?.contacts.activeOrdered() ?? const <EmergencyContact>[];
    final contacts = state.contacts.isEmpty ? activeContacts : state.contacts;
    final selectedIds = state.selectedContactIds;
    final isIdle = phase == EmergencyPhase.idle;

    final phaseColor = switch (phase) {
      EmergencyPhase.idle => _MainScreenState.green,
      EmergencyPhase.completed => _MainScreenState.green,
      EmergencyPhase.cancelled => mutedColor,
      EmergencyPhase.error => _MainScreenState.red,
      EmergencyPhase.preparing ||
      EmergencyPhase.countdown ||
      EmergencyPhase.awaitingConfirmation ||
      EmergencyPhase.helpConfirmed =>
        _MainScreenState.red,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          pageTitle(
            tr('الطوارئ', 'Emergency'),
            tr(
              'جهات الاتصال والتنبيهات المباشرة',
              'Contacts and live alerts',
            ),
          ),
          const SizedBox(height: 22),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: phaseColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: phaseColor.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: phaseColor.withValues(alpha: 0.14),
                  ),
                  child: Icon(
                    _emergencyPhaseIcon(phase),
                    color: phaseColor,
                    size: 34,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _emergencyPhaseTitle(phase),
                        style: TextStyle(
                          color: textColor,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _emergencyPhaseSubtitle(phase),
                        style: TextStyle(
                          color: mutedColor,
                          fontSize: 12.5,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (state.isSimulated) ...[
            const SizedBox(height: 12),
            _emergencyBanner(
              icon: Icons.science_outlined,
              color: _MainScreenState.orange,
              text: tr(
                'وضع المحاكاة — لن يتم إرسال SMS حقيقي.',
                'Simulation mode — no real SMS is sent.',
              ),
            ),
          ],

          if (phase == EmergencyPhase.countdown ||
              phase == EmergencyPhase.preparing) ...[
            const SizedBox(height: 20),
            Center(child: _emergencyCountdownRing(state.remainingSeconds)),
            const SizedBox(height: 8),
            Center(
              child: Text(
                tr('الوقت المتبقي قبل الإرسال', 'Time left before alerts go out'),
                style: TextStyle(color: mutedColor, fontSize: 12.5),
              ),
            ),
          ],

          if (state.errorMessage != null) ...[
            const SizedBox(height: 14),
            _emergencyBanner(
              icon: Icons.error_outline_rounded,
              color: _MainScreenState.red,
              text: state.errorMessage!,
            ),
          ],

          if (accident != null) ...[
            const SizedBox(height: 26),
            Text(
              tr('معلومات الحادث', 'Incident Information'),
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            infoCard(
              Icons.access_time_rounded,
              tr('وقت الحادث', 'Accident Time'),
              _formatDateTime(accident.detectedAt),
              _MainScreenState.green,
            ),
            const SizedBox(height: 12),
            infoCard(
              Icons.confirmation_number_outlined,
              tr('الرمز المرجعي', 'Reference Code'),
              accident.referenceCode,
              _MainScreenState.orange,
            ),
            const SizedBox(height: 12),
            infoCard(
              Icons.location_on_rounded,
              tr('الموقع', 'Location'),
              (accident.lat != null && accident.lng != null)
                  ? '${accident.lat!.toStringAsFixed(5)}, '
                      '${accident.lng!.toStringAsFixed(5)}'
                  : tr('غير متاح', 'Unavailable'),
              (accident.lat != null && accident.lng != null)
                  ? _MainScreenState.green
                  : _MainScreenState.orange,
            ),
          ],

          const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('جهات اتصال الطوارئ', 'Emergency Contacts'),
                  style: TextStyle(
                    color: textColor,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isIdle && contacts.isNotEmpty)
                TextButton(
                  onPressed: selectAllEmergencyContacts,
                  child: Text(tr('تحديد الكل', 'Select all')),
                ),
            ],
          ),
          const SizedBox(height: 10),

          if (contacts.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _MainScreenState.orange.withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                tr(
                  'لا توجد جهات اتصال بعد. أضف حتى 5 أرقام من شاشة الإعدادات.',
                  'No contacts yet. Add up to 5 numbers from Settings.',
                ),
                style: TextStyle(color: mutedColor, fontSize: 12.5, height: 1.5),
              ),
            )
          else
            for (final contact in contacts)
              _emergencyContactTile(
                contact,
                selectedIds.contains(contact.id),
              ),

          if (state.message != null && state.message!.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              tr('نص الرسالة', 'Alert Message'),
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: mutedColor.withValues(alpha: 0.18),
                ),
              ),
              child: Text(
                state.message!,
                style: TextStyle(
                  color: textColor,
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ),
          ],

          if (state.alerts.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              tr('التنبيهات', 'Alerts'),
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            for (final alert in state.alerts) _emergencyAlertTile(alert),
          ],

          const SizedBox(height: 26),
          ..._emergencyActions(state),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  List<Widget> _emergencyActions(EmergencyUiState state) {
    switch (state.phase) {
      case EmergencyPhase.preparing:
      case EmergencyPhase.countdown:
        return [
          _emergencyPrimaryAction(
            tr('أنا بخير', 'I am OK'),
            Icons.check_circle_outline_rounded,
            _MainScreenState.green,
            () => unawaited(cancelAlert()),
          ),
          const SizedBox(height: 12),
          _emergencySecondaryAction(
            tr('أحتاج المساعدة الآن', 'Confirm Help Now'),
            Icons.emergency_rounded,
            () => unawaited(confirmHelp()),
          ),
        ];
      case EmergencyPhase.awaitingConfirmation:
      case EmergencyPhase.helpConfirmed:
        return [
          _emergencyPrimaryAction(
            tr('أنا بخير الآن', 'I am safe now'),
            Icons.verified_rounded,
            _MainScreenState.green,
            () => unawaited(completeEmergency()),
          ),
          if (state.alerts.any((alert) => alert.isPending)) ...[
            const SizedBox(height: 12),
            _emergencySecondaryAction(
              tr('إرسال الرسائل عبر SMS', 'Send alerts via SMS'),
              Icons.sms_outlined,
              () => unawaited(_sendAllPendingAlerts()),
            ),
          ],
          const SizedBox(height: 12),
          _emergencySecondaryAction(
            tr('إعادة تعيين', 'Reset'),
            Icons.refresh_rounded,
            () => unawaited(resetEmergency()),
          ),
        ];
      case EmergencyPhase.cancelled:
      case EmergencyPhase.completed:
      case EmergencyPhase.error:
        return [
          _emergencyPrimaryAction(
            tr('إعادة تعيين', 'Reset'),
            Icons.refresh_rounded,
            _MainScreenState.green,
            () => unawaited(resetEmergency()),
          ),
        ];
      case EmergencyPhase.idle:
        return [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: mutedColor.withValues(alpha: 0.18)),
            ),
            child: Text(
              tr(
                'لاختبار النظام، افتح شاشة المراقبة واضغط «اختبار تنبيه الحادث».',
                'To test the flow, open Monitoring and tap “Test Accident Alert”.',
              ),
              style: TextStyle(color: mutedColor, fontSize: 12.5, height: 1.5),
            ),
          ),
        ];
    }
  }

  Future<void> _sendAllPendingAlerts() async {
    final pending = _emergencyState.alerts
        .where((alert) => alert.isPending)
        .toList(growable: false);
    for (final alert in pending) {
      await sendAlertViaSms(alert);
    }
  }

  Widget _emergencyContactTile(EmergencyContact contact, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: (selected ? _MainScreenState.green : mutedColor)
                .withValues(alpha: 0.24),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: CheckboxListTile(
          value: selected,
          onChanged: (_) => toggleEmergencyContact(contact.id),
          activeColor: _MainScreenState.green,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            contact.name,
            style: TextStyle(
              color: textColor,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            contact.relationship == null || contact.relationship!.isEmpty
                ? contact.phoneDisplay
                : '${contact.phoneDisplay} · ${contact.relationship}',
            style: TextStyle(color: mutedColor, fontSize: 12),
          ),
        ),
      ),
    );
  }

  Widget _emergencyAlertTile(EmergencyAlert alert) {
    final color = switch (alert.status) {
      AlertStatus.sentToCarrier || AlertStatus.delivered =>
        _MainScreenState.green,
      AlertStatus.failed || AlertStatus.abandoned => _MainScreenState.red,
      AlertStatus.cancelled => mutedColor,
      _ => _MainScreenState.orange,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.sms_outlined, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.contactNameSnapshot,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _emergencyAlertStatusLabel(alert.status),
                  style: TextStyle(color: mutedColor, fontSize: 12),
                ),
              ],
            ),
          ),
          if (alert.isPending)
            TextButton(
              onPressed: () => unawaited(sendAlertViaSms(alert)),
              child: Text(tr('إرسال', 'Send')),
            ),
        ],
      ),
    );
  }

  Widget _emergencyCountdownRing(int seconds) {
    return Container(
      width: 140,
      height: 140,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _MainScreenState.red.withValues(alpha: 0.08),
        border: Border.all(color: _MainScreenState.red, width: 5),
      ),
      child: Center(
        child: Text(
          '$seconds',
          style: const TextStyle(
            color: _MainScreenState.red,
            fontSize: 52,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  Widget _emergencyBanner({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: textColor, fontSize: 12, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emergencyPrimaryAction(
    String label,
    IconData icon,
    Color color,
    VoidCallback onPressed,
  ) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 22),
        label: Text(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  Widget _emergencySecondaryAction(
    String label,
    IconData icon,
    VoidCallback onPressed,
  ) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 21),
        label: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: _MainScreenState.red,
          side: BorderSide(
            color: _MainScreenState.red.withValues(alpha: 0.5),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  IconData _emergencyPhaseIcon(EmergencyPhase phase) {
    switch (phase) {
      case EmergencyPhase.idle:
        return Icons.shield_outlined;
      case EmergencyPhase.preparing:
      case EmergencyPhase.countdown:
        return Icons.warning_amber_rounded;
      case EmergencyPhase.awaitingConfirmation:
      case EmergencyPhase.helpConfirmed:
        return Icons.emergency_rounded;
      case EmergencyPhase.cancelled:
        return Icons.cancel_outlined;
      case EmergencyPhase.completed:
        return Icons.verified_rounded;
      case EmergencyPhase.error:
        return Icons.error_outline_rounded;
    }
  }

  String _emergencyPhaseTitle(EmergencyPhase phase) {
    switch (phase) {
      case EmergencyPhase.idle:
        return tr('لا يوجد تنبيه نشط', 'No active emergency');
      case EmergencyPhase.preparing:
        return tr('جارٍ التحضير', 'Preparing');
      case EmergencyPhase.countdown:
        return tr('تم اكتشاف حادث محتمل', 'Possible accident detected');
      case EmergencyPhase.awaitingConfirmation:
        return tr('تم تفعيل التنبيه', 'Alerts triggered');
      case EmergencyPhase.helpConfirmed:
        return tr('تم تأكيد طلب المساعدة', 'Help confirmed');
      case EmergencyPhase.cancelled:
        return tr('تم الإلغاء', 'Cancelled');
      case EmergencyPhase.completed:
        return tr('تم تأكيد السلامة', 'Marked safe');
      case EmergencyPhase.error:
        return tr('حدث خطأ', 'Something went wrong');
    }
  }

  String _emergencyPhaseSubtitle(EmergencyPhase phase) {
    switch (phase) {
      case EmergencyPhase.idle:
        return tr(
          'التطبيق جاهز. سيتم تنبيه جهات الاتصال عند اكتشاف حادث.',
          'The app is ready. Contacts are alerted when a crash is detected.',
        );
      case EmergencyPhase.preparing:
        return tr(
          'يتم تجهيز بيانات الحادث والموقع.',
          'Preparing the incident details and location.',
        );
      case EmergencyPhase.countdown:
        return tr(
          'اضغط «أنا بخير» للإلغاء أو «أحتاج المساعدة الآن» للإرسال فورًا.',
          'Tap “I am OK” to cancel, or “Confirm Help Now” to send immediately.',
        );
      case EmergencyPhase.awaitingConfirmation:
        return tr(
          'تم تسجيل التنبيهات. يمكنك إرسالها عبر SMS وتأكيد سلامتك.',
          'Alerts were recorded. Send them via SMS and confirm that you are safe.',
        );
      case EmergencyPhase.helpConfirmed:
        return tr(
          'تم تأكيد طلب المساعدة. جهات الاتصال بحاجة إلى إرسال الرسالة.',
          'Help was confirmed. Contacts still need the SMS to be sent.',
        );
      case EmergencyPhase.cancelled:
        return tr(
          'تم إلغاء التنبيه ولم يتم إرسال أي رسالة.',
          'The alert was cancelled and no message was sent.',
        );
      case EmergencyPhase.completed:
        return tr(
          'تم تأكيد أنك بخير وتسجيل الحادث في السجل.',
          'You were marked safe and the incident is in History.',
        );
      case EmergencyPhase.error:
        return tr(
          'تعذر إكمال إجراء الطوارئ. أعد المحاولة.',
          'The emergency action could not be completed. Try again.',
        );
    }
  }

  String _emergencyAlertStatusLabel(AlertStatus status) {
    switch (status) {
      case AlertStatus.unknown:
        return tr('غير معروفة', 'Unknown');
      case AlertStatus.queued:
        return tr('في الانتظار', 'Queued');
      case AlertStatus.sending:
        return tr('جارٍ الإرسال', 'Sending');
      case AlertStatus.sentToCarrier:
        return tr('تم تسليمها للشبكة', 'Sent to carrier');
      case AlertStatus.delivered:
        return tr('تم التوصيل', 'Delivered');
      case AlertStatus.failed:
        return tr('فشل الإرسال', 'Failed');
      case AlertStatus.cancelled:
        return tr('ملغاة', 'Cancelled');
      case AlertStatus.abandoned:
        return tr('تم التخلي عنها', 'Abandoned');
    }
  }
}
