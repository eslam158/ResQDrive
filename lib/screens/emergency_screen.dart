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
    final busy = _emergencyActionBusy;

    final phaseColor = switch (phase) {
      EmergencyPhase.idle => p.safe,
      EmergencyPhase.completed => p.safe,
      EmergencyPhase.cancelled => mutedColor,
      EmergencyPhase.error => p.danger,
      EmergencyPhase.preparing ||
      EmergencyPhase.countdown ||
      EmergencyPhase.awaitingConfirmation ||
      EmergencyPhase.helpConfirmed =>
        p.danger,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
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
          Semantics(
            container: true,
            liveRegion: true,
            label: _emergencyPhaseTitle(phase),
            value: _emergencyPhaseSubtitle(phase),
            child: ExcludeSemantics(
              child: AppCard(
                padding: const EdgeInsets.all(20),
                color: phaseColor.withValues(alpha: p.isDark ? 0.10 : 0.08),
                borderColor: phaseColor.withValues(alpha: 0.32),
                glow: isIdle ? null : phaseColor,
                child: Row(
                  children: [
                    IconBadge(
                      icon: _emergencyPhaseIcon(phase),
                      color: phaseColor,
                      size: 60,
                      iconSize: 31,
                      radius: 20,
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
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _emergencyPhaseSubtitle(phase),
                            style: TextStyle(
                              color: mutedColor,
                              fontSize: 12.5,
                              height: 1.55,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (state.isSimulated) ...[
            const SizedBox(height: 12),
            _emergencyBanner(
              icon: Icons.science_outlined,
              color: p.warn,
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
                tr('الوقت المتبقي قبل الإرسال',
                    'Time left before alerts are prepared'),
                style: TextStyle(color: mutedColor, fontSize: 12.5),
              ),
            ),
          ],
          if (busy) ...[
            const SizedBox(height: 14),
            _emergencyBanner(
              icon: Icons.hourglass_top_rounded,
              color: p.warn,
              text: tr('جارٍ تنفيذ الإجراء... يرجى الانتظار.',
                  'Processing action... please wait.'),
            ),
          ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 14),
            _emergencyBanner(
              icon: Icons.error_outline_rounded,
              color: p.danger,
              text: state.errorMessage!,
            ),
          ],
          if (isIdle && contacts.isEmpty) ...[
            const SizedBox(height: 14),
            _emergencyBanner(
              icon: Icons.group_off_outlined,
              color: p.warn,
              text: tr(
                'لا توجد جهات اتصال للطوارئ. أضف جهة اتصال واحدة على الأقل قبل الاعتماد على التنبيهات.',
                'No emergency contacts are available. Add at least one contact before relying on alerts.',
              ),
            ),
          ],
          if (accident != null &&
              !_hasValidCoordinates(accident.lat, accident.lng)) ...[
            const SizedBox(height: 14),
            _emergencyBanner(
              icon: Icons.location_off_outlined,
              color: p.warn,
              text: tr(
                'موقع الحادث غير متاح. ستتضمن الرسالة ملاحظة واضحة بعدم توفر الموقع.',
                'Incident location is unavailable. Messages will include an explicit unavailable-location note.',
              ),
            ),
          ],
          if (accident != null) ...[
            const SizedBox(height: 26),
            Text(
              tr('معلومات الحادث', 'Incident Information'),
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            infoCard(
              Icons.access_time_rounded,
              tr('وقت الحادث', 'Accident Time'),
              _formatDateTime(accident.detectedAt),
              p.safe,
            ),
            const SizedBox(height: 12),
            infoCard(
              Icons.confirmation_number_outlined,
              tr('الرمز المرجعي', 'Reference Code'),
              accident.referenceCode,
              p.warn,
            ),
            const SizedBox(height: 12),
            infoCard(
              Icons.location_on_rounded,
              tr('الموقع', 'Location'),
              _hasValidCoordinates(accident.lat, accident.lng)
                  ? tr('متاح', 'Available')
                  : tr('غير متاح', 'Unavailable'),
              _hasValidCoordinates(accident.lat, accident.lng)
                  ? p.safe
                  : p.warn,
            ),
            if (_hasValidCoordinates(accident.lat, accident.lng)) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final opened = await _launchMapsLocation(
                      accident.lat!,
                      accident.lng!,
                    );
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
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isIdle && contacts.isNotEmpty)
                Semantics(
                  button: true,
                  child: TextButton(
                    onPressed: _emergencyActionBusy
                        ? null
                        : selectAllEmergencyContacts,
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    child: Text(tr('تحديد الكل', 'Select all')),
                  ),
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
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(
                  color: p.warn.withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                tr(
                  'لا توجد جهات اتصال بعد. أضف حتى 5 أرقام من شاشة الإعدادات.',
                  'No contacts yet. Add up to 5 numbers from Settings.',
                ),
                style:
                    TextStyle(color: mutedColor, fontSize: 12.5, height: 1.5),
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
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(
                  color: mutedColor.withValues(alpha: 0.18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.message!,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                  Builder(builder: (context) {
                    final metrics =
                        EmergencyMessageBuilder.estimateSms(state.message!);
                    if (!metrics.isMultiSegment) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        tr(
                          'تنبيه: قد تستخدم هذه الرسالة ${metrics.segmentCount} أجزاء SMS (${metrics.encoding}).',
                          'Warning: this message may use ${metrics.segmentCount} SMS segments (${metrics.encoding}).',
                        ),
                        style: TextStyle(
                          color: p.warn,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  }),
                ],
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
                fontWeight: FontWeight.w700,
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
    final busy = _emergencyActionBusy;
    switch (state.phase) {
      case EmergencyPhase.preparing:
      case EmergencyPhase.countdown:
        return [
          _emergencyPrimaryAction(
            tr('أنا بخير', 'I am OK'),
            Icons.check_circle_outline_rounded,
            p.safe,
            busy ? null : () => unawaited(cancelAlert()),
            busy: busy,
            semanticHint: tr('يلغي تنبيه الطوارئ الحالي.',
                'Cancels the current emergency alert.'),
          ),
          const SizedBox(height: 12),
          _emergencySecondaryAction(
            tr('تأكيد طلب المساعدة الآن', 'Confirm Help Now'),
            Icons.emergency_rounded,
            busy ? null : () => unawaited(confirmHelp()),
            busy: busy,
            semanticHint: tr('يؤكد حالة الطوارئ ويجهز رسائل المساعدة.',
                'Confirms emergency and prepares help messages.'),
          ),
        ];
      case EmergencyPhase.awaitingConfirmation:
      case EmergencyPhase.helpConfirmed:
        return [
          _emergencyPrimaryAction(
            tr('أنا بخير الآن', 'I am safe now'),
            Icons.verified_rounded,
            p.safe,
            busy ? null : () => unawaited(completeEmergency()),
            busy: busy,
            semanticHint: tr(
                'يغلق حالة الطوارئ الحالية.', 'Closes the current emergency.'),
          ),
          if (state.alerts.any((alert) => alert.isPending)) ...[
            const SizedBox(height: 12),
            _emergencySecondaryAction(
              tr('فتح رسالة SMS التالية', 'Open next SMS'),
              Icons.sms_outlined,
              busy ? null : () => unawaited(sendPendingAlertsSequentially()),
              busy: busy,
              semanticHint: tr('يفتح تطبيق الرسائل لمستلم واحد فقط.',
                  'Opens SMS composer for one recipient only.'),
            ),
          ],
          const SizedBox(height: 12),
          _emergencySecondaryAction(
            tr('اتصال بالإسعاف 123', 'Call ambulance 123'),
            Icons.call_rounded,
            busy ? null : () => unawaited(_confirmEmergencyCallAmbulance()),
            busy: busy,
            semanticHint: tr(
              'يفتح تطبيق الاتصال برقم 123 بعد التأكيد. لا يتم إجراء المكالمة تلقائياً.',
              'Opens dialer for 123 after confirmation. Does not place the call automatically.',
            ),
          ),
          const SizedBox(height: 12),
          _emergencySecondaryAction(
            tr('إعادة تعيين', 'Reset'),
            Icons.refresh_rounded,
            busy ? null : () => unawaited(resetEmergency()),
            busy: busy,
          ),
        ];
      case EmergencyPhase.cancelled:
      case EmergencyPhase.completed:
      case EmergencyPhase.error:
        return [
          _emergencyPrimaryAction(
            tr('إعادة تعيين', 'Reset'),
            Icons.refresh_rounded,
            p.safe,
            busy ? null : () => unawaited(resetEmergency()),
            busy: busy,
          ),
        ];
      case EmergencyPhase.idle:
        return [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(color: mutedColor.withValues(alpha: 0.18)),
            ),
            child: Text(
              tr(
                'لا توجد حالة طوارئ نشطة. جرّب التدفق من شاشة المراقبة بزر "اختبار تنبيه الحادث"، أو أرسل رسالة SMS تجريبية حقيقية إلى أول جهة اتصال للتأكد أن الإرسال التلقائي يعمل على هذا الهاتف.',
                'No active emergency. Test the flow from Monitoring with "Test Accident Alert", or send a real test SMS to your first contact to confirm automatic sending works on this phone.',
              ),
              style: TextStyle(color: mutedColor, fontSize: 12.5, height: 1.5),
            ),
          ),
          const SizedBox(height: 12),
          _emergencySecondaryAction(
            tr('إرسال رسالة SMS تجريبية', 'Send a test SMS'),
            Icons.sms_outlined,
            busy ? null : () => unawaited(sendTestSms()),
            busy: busy,
          ),
        ];
    }
  }

  Widget _emergencyContactTile(EmergencyContact contact, bool selected) {
    final phase = _emergencyState.phase;
    final canEdit = phase == EmergencyPhase.idle && !_emergencyActionBusy;
    final subtitle =
        contact.relationship == null || contact.relationship!.isEmpty
            ? contact.phoneDisplay
            : '${contact.phoneDisplay} • ${contact.relationship}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        checked: selected,
        enabled: canEdit,
        label: tr('جهة اتصال للطوارئ', 'Emergency contact'),
        value: '${contact.name}, $subtitle',
        hint: canEdit
            ? tr('اضغط للتحديد أو الإلغاء.', 'Tap to select or unselect.')
            : tr('لا يمكن تغيير الاختيار أثناء حالة طوارئ نشطة.',
                'Selection is locked during an active emergency.'),
        child: Material(
          color: cardColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.tile),
            side: BorderSide(
              color: (selected ? p.safe : mutedColor)
                  .withValues(alpha: 0.24),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: CheckboxListTile(
            value: selected,
            onChanged:
                canEdit ? (_) => toggleEmergencyContact(contact.id) : null,
            activeColor: p.safe,
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            minVerticalPadding: 12,
            title: Text(
              contact.name,
              style: TextStyle(
                color: textColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              subtitle,
              style: TextStyle(color: mutedColor, fontSize: 12),
            ),
          ),
        ),
      ),
    );
  }

  Widget _emergencyAlertTile(EmergencyAlert alert) {
    final busy = _emergencyActionBusy;
    final color = switch (alert.status) {
      AlertStatus.sentToCarrier ||
      AlertStatus.delivered =>
        p.safe,
      AlertStatus.failed || AlertStatus.abandoned => p.danger,
      AlertStatus.cancelled => mutedColor,
      _ => p.warn,
    };
    final statusLabel = _emergencyAlertStatusLabel(alert.status);

    return Semantics(
      container: true,
      label: tr('تنبيه لجهة اتصال', 'Contact alert'),
      value: '${alert.contactNameSnapshot}, $statusLabel',
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(AppRadius.tile),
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
                    statusLabel,
                    style:
                        TextStyle(color: mutedColor, fontSize: 12, height: 1.4),
                  ),
                  if (alert.status == AlertStatus.composerOpened)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        tr(
                          'لم يتم تأكيد الإرسال أو التسليم من التطبيق.',
                          'Sending/delivery is not confirmed by the app.',
                        ),
                        style: TextStyle(color: mutedColor, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
            if (alert.isPending)
              Semantics(
                button: true,
                enabled: !busy,
                label: tr('فتح رسالة SMS', 'Open SMS composer'),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minHeight: 48, minWidth: 48),
                  child: TextButton(
                    onPressed:
                        busy ? null : () => unawaited(sendAlertViaSms(alert)),
                    child: Text(tr('فتح SMS', 'Open SMS')),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _emergencyCountdownRing(int seconds) {
    final label =
        tr('الوقت المتبقي $seconds ثانية', '$seconds seconds remaining');
    final total = countdownSeconds < 1 ? 1 : countdownSeconds;
    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: CountdownRing(
          progress: (seconds / total).clamp(0.0, 1.0).toDouble(),
          color: p.danger,
          size: 168,
          strokeWidth: 11,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$seconds',
                style: TextStyle(
                  color: textColor,
                  fontSize: 54,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                tr('ثانية', 'seconds'),
                style: TextStyle(color: mutedColor, fontSize: 12),
              ),
            ],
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
    return AppBanner(icon: icon, color: color, text: text);
  }

  Future<void> _confirmEmergencyCallAmbulance() async {
    if (_emergencyActionBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Row(
            children: [
              IconBadge(icon: Icons.call_rounded, color: p.danger, size: 42),
              const SizedBox(width: 12),
              Expanded(child: Text(tr('الاتصال بالإسعاف؟', 'Call ambulance?'))),
            ],
          ),
          content: Text(
            tr(
              'سيتم فتح تطبيق الاتصال على الرقم 123. لن يتم إجراء المكالمة تلقائياً؛ اضغط زر الاتصال بنفسك للتأكيد.',
              'This will open the dialer for 123. The call will NOT be placed automatically. Press Call yourself to confirm.',
            ),
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: p.textMuted),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: p.danger,
                foregroundColor: p.onDanger,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('فتح الاتصال', 'Open dialer')),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _runEmergencyAction(() async {
      const launcher = UrlLauncherEmergencyCallLauncher();
      final opened = await launcher.openDialer(number: '123');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            opened
                ? tr(
                    'تم فتح تطبيق الاتصال على 123. لم يتم تأكيد إتمام المكالمة.',
                    'Dialer opened for 123. Call completion is not confirmed.',
                  )
                : tr(
                    'تعذر فتح تطبيق الاتصال. اتصل بـ 123 يدوياً إن استطعت.',
                    'Could not open dialer. Call 123 manually if you can.',
                  ),
          ),
        ),
      );
    });
  }

  Widget _emergencyPrimaryAction(
    String label,
    IconData icon,
    Color color,
    VoidCallback? onPressed, {
    bool busy = false,
    String? semanticHint,
  }) {
    final foreground = color == p.danger ? p.onDanger : p.onSafe;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      hint: semanticHint,
      child: SizedBox(
        width: double.infinity,
        height: 58,
        child: ElevatedButton.icon(
          onPressed: onPressed,
          icon: busy
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: foreground,
                  ),
                )
              : Icon(icon, size: 22),
          label: Text(
            label,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: color,
            foregroundColor: foreground,
            minimumSize: const Size(double.infinity, 58),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        ),
      ),
    );
  }

  Widget _emergencySecondaryAction(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    bool busy = false,
    String? semanticHint,
  }) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      hint: semanticHint,
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 21),
          label: Text(
            label,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: p.danger,
            minimumSize: const Size(double.infinity, 56),
            side: BorderSide(
              color: p.danger.withValues(alpha: 0.5),
              width: 1.3,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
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
          'التطبيق جاهز. عند اكتشاف حادث تُرسل رسالة SMS تلقائياً إلى جهات اتصالك، وتعطي الإحداثيات والخريطة، ولا تحتاج إنترنت.',
          'The app is ready. If a crash is detected, an SMS goes out to your contacts automatically with the coordinates and a map link, and it needs no internet.',
        );
      case EmergencyPhase.preparing:
        return tr(
          'جارٍ تجهيز بيانات الحادث والموقع. يمكنك الإلغاء إذا كان التنبيه خاطئاً.',
          'Preparing incident details and location. You can cancel if this is a false alert.',
        );
      case EmergencyPhase.countdown:
        return tr(
          'اضغط "أنا بخير" للإلغاء، أو "تأكيد طلب المساعدة الآن" لتجهيز التنبيهات فوراً.',
          'Tap "I am OK" to cancel, or "Confirm Help Now" to prepare alerts immediately.',
        );
      case EmergencyPhase.awaitingConfirmation:
        return tr(
          'تم إرسال التنبيهات تلقائياً. لو ظهر زر تطبيق الرسائل فالرسالة لم تُرسل تلقائياً؛ أكملها من تطبيق SMS ثم ضع علامة أنك بخير عند الأمان.',
          'Alerts were sent automatically. If an SMS app button is showing, that message was not sent automatically; finish it in your SMS app, then mark yourself safe when appropriate.',
        );
      case EmergencyPhase.helpConfirmed:
        return tr(
          'تم تأكيد طلب المساعدة. جهات الاتصال ما زالت بحاجة إلى فتح رسالة SMS والتأكيد داخل تطبيق الرسائل.',
          'Help was confirmed. Contacts still need the SMS composer opened and sending confirmed in your SMS app.',
        );
      case EmergencyPhase.cancelled:
        return tr(
          'تم إلغاء التنبيه. لم يتم فتح رسالة SMS كإرسال مؤكد من هذا الإجراء.',
          'The alert was cancelled. No SMS was confirmed as sent by this action.',
        );
      case EmergencyPhase.completed:
        return tr(
          'تم وضع علامة أنك بخير.',
          'You were marked safe.',
        );
      case EmergencyPhase.error:
        return tr(
          'تعذر إكمال إجراء الطوارئ. يمكنك المحاولة مرة أخرى.',
          'The emergency action could not be completed. Try again.',
        );
    }
  }

  String _emergencyAlertStatusLabel(AlertStatus status) {
    switch (status) {
      case AlertStatus.unknown:
        return tr('غير معروف', 'Unknown');
      case AlertStatus.queued:
        return tr('في الانتظار', 'Queued');
      case AlertStatus.sending:
        return tr('جارٍ الإرسال', 'Sending');
      case AlertStatus.composerOpened:
        return tr('تم فتح تطبيق الرسائل (بانتظار تأكيد المستخدم)',
            'Composer opened (user confirmation pending)');
      case AlertStatus.sentToCarrier:
        return tr('تم التسليم للشبكة', 'Sent to carrier');
      case AlertStatus.delivered:
        return tr('تم التسليم', 'Delivered');
      case AlertStatus.failed:
        return tr('فشل الإرسال', 'Failed');
      case AlertStatus.cancelled:
        return tr('ملغي', 'Cancelled');
      case AlertStatus.abandoned:
        return tr('تم التخلي عنه', 'Abandoned');
    }
  }
}
