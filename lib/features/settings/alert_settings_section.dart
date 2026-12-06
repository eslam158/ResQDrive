import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/data.dart';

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
  static const _green = Color(0xFF16A36A);

  late AppSettings _settings;
  late double _countdown;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  StreamSubscription<AppSettings>? _subscription;

  Color get _card => widget.isDark ? const Color(0xFF1D2939) : Colors.white;
  Color get _text =>
      widget.isDark ? const Color(0xFFF5F7FA) : const Color(0xFF101827);
  Color get _muted =>
      widget.isDark ? const Color(0xFF98A2B3) : const Color(0xFF667085);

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

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _muted.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.notifications_active_outlined,
                color: _green,
                size: 23,
              ),
              const SizedBox(width: 11),
              Text(
                _tr('إعدادات التنبيه', 'Alert Settings'),
                style: TextStyle(
                  color: _text,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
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
                style: const TextStyle(
                  color: _green,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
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
            activeColor: _green,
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
              hintStyle: TextStyle(color: _muted, fontSize: 12.5),
              prefixIcon: Icon(Icons.person_outline_rounded, color: _muted),
              suffixIcon: IconButton(
                tooltip: _tr('حفظ الاسم', 'Save name'),
                onPressed: _saveName,
                icon: const Icon(Icons.check_rounded, color: _green),
              ),
              filled: true,
              fillColor: widget.isDark
                  ? const Color(0xFF101827).withValues(alpha: 0.55)
                  : const Color(0xFFF5F7FA),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _muted.withValues(alpha: 0.20)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: _muted.withValues(alpha: 0.20)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _green),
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
          activeThumbColor: _green,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
