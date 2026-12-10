import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/data.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_widgets.dart';

/// Alert-related settings bound to [SettingsRepository] (Phase 10).
///
/// Kept as a feature widget so the existing Settings screen only adds a
/// section. Colors match the app; no other screen is restyled.
class AlertSettingsSection extends StatefulWidget {
  const AlertSettingsSection({
    super.key,
    required this.settings,
    required this.isDark,
    required this.isArabic,
  });

  final SettingsRepository settings;
  final bool isDark;
  final bool isArabic;

  @override
  State<AlertSettingsSection> createState() => _AlertSettingsSectionState();
}

class _AlertSettingsSectionState extends State<AlertSettingsSection> {
  AppPalette get _p => AppPalette.byMode(widget.isDark);
  Color get _green => _p.safe;

  late AppSettings _settings;
  late double _countdown;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  StreamSubscription<AppSettings>? _subscription;

  Color get _text => _p.text;

  String _tr(String ar, String en) => widget.isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _settings = widget.settings.current;
    _countdown = _settings.safeCountdownSec.toDouble();
    _name.text = _settings.userDisplayName ?? '';
    _nameFocus.addListener(_onNameFocusChanged);
    _subscription = widget.settings.watch().listen((value) {
      if (!mounted) return;
      setState(() {
        _settings = value;
        _countdown = value.safeCountdownSec.toDouble();
      });
      if (!_nameFocus.hasFocus) {
        final next = value.userDisplayName ?? '';
        if (_name.text != next) _name.text = next;
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _nameFocus.removeListener(_onNameFocusChanged);
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onNameFocusChanged() {
    if (!_nameFocus.hasFocus) _saveName();
  }

  void _saveName() {
    final value = _name.text.trim();
    unawaited(
      widget.settings.update(
        (settings) => settings.copyWith(
          userDisplayName: value.isEmpty ? null : value,
        ),
      ),
    );
  }

  void _setCountdown(double value) {
    setState(() => _countdown = value);
  }

  void _persistCountdown(double value) {
    unawaited(
      widget.settings.update(
        (settings) => settings.copyWith(countdownSec: value.round()),
      ),
    );
  }

  void _setSound(bool value) {
    unawaited(
      widget.settings.update(
        (settings) => settings.copyWith(soundEnabled: value),
      ),
    );
  }

  void _setVibration(bool value) {
    unawaited(
      widget.settings.update(
        (settings) => settings.copyWith(vibrationEnabled: value),
      ),
    );
  }

  void _setAutoCallEmergency(bool value) {
    unawaited(
      widget.settings.update(
        (settings) => settings.copyWith(autoCallEmergency: value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(
                icon: Icons.notifications_active_outlined,
                color: _green,
                size: 38,
                iconSize: 21,
              ),
              const SizedBox(width: 12),
              Text(
                _tr('إعدادات التنبيه', 'Alert settings'),
                style: TextStyle(
                  color: _text,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  _tr('مدة العد التنازلي', 'Countdown'),
                  style: TextStyle(
                    color: _text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _tr(
                  '${_countdown.round()} ثانية',
                  '${_countdown.round()} s',
                ),
                style: TextStyle(
                  color: _green,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('countdown_slider'),
            value: _countdown.clamp(5, 30).toDouble(),
            min: 5,
            max: 30,
            divisions: 25,
            label: '${_countdown.round()}',
            onChanged: _setCountdown,
            onChangeEnd: _persistCountdown,
          ),
          const SizedBox(height: 4),
          _switchRow(
            icon: Icons.volume_up_outlined,
            title: _tr('الصوت', 'Sound'),
            value: _settings.soundEnabled,
            onChanged: _setSound,
          ),
          const SizedBox(height: 4),
          _switchRow(
            icon: Icons.vibration_rounded,
            title: _tr('الاهتزاز', 'Vibration'),
            value: _settings.vibrationEnabled,
            onChanged: _setVibration,
          ),
          const SizedBox(height: 4),
          _switchRow(
            icon: Icons.phone_in_talk_outlined,
            title: _tr(
              'اتصال تلقائي بالطوارئ (123)',
              'Call 123 automatically after a crash',
            ),
            value: _settings.autoCallEmergency,
            onChanged: _setAutoCallEmergency,
          ),
          const SizedBox(height: 14),
          Text(
            _tr('اسم المستخدم', 'User Display Name'),
            style: TextStyle(
              color: _text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('display_name_field'),
            controller: _name,
            focusNode: _nameFocus,
            style: TextStyle(color: _text),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _saveName(),
            decoration: InputDecoration(
              hintText: _tr('الاسم الذي يظهر في التنبيه', 'Name shown in alerts'),
              prefixIcon: const Icon(Icons.person_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _tr('حفظ الاسم', 'Save name'),
                onPressed: _saveName,
                icon: Icon(Icons.check_rounded, color: _green),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Icon(icon, color: _green, size: 21),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: _text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
