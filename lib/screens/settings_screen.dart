part of '../main.dart';

extension _SettingsScreenExtension on _MainScreenState {
  Widget settingsScreen() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          pageTitle(
            tr('الإعدادات', 'Settings'),
            tr('تخصيص إعدادات التطبيق', 'Customize the app'),
          ),

          const SizedBox(height: 24),

          // Appearance
          SectionHeader(tr('المظهر', 'Appearance')),
          _settingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _settingsHeader(
                  Icons.palette_outlined,
                  tr('وضع الشاشة', 'Display mode'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _themeTile(
                        title: tr('داكن', 'Dark'),
                        icon: Icons.dark_mode_rounded,
                        preview: AppPalette.dark,
                        selected: widget.isDark,
                        onTap: () {
                          if (!widget.isDark) widget.onThemeChanged(true);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _themeTile(
                        title: tr('فاتح', 'Light'),
                        icon: Icons.light_mode_rounded,
                        preview: AppPalette.light,
                        selected: !widget.isDark,
                        onTap: () {
                          if (widget.isDark) widget.onThemeChanged(false);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Language
          SectionHeader(tr('اللغة', 'Language')),
          _settingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _settingsHeader(
                  Icons.language_rounded,
                  tr('لغة التطبيق', 'App language'),
                ),
                const SizedBox(height: 14),
                _settingsOption(
                  icon: Icons.translate_rounded,
                  title: 'العربية',
                  selected: widget.isArabic,
                  onTap: () {
                    if (!widget.isArabic) widget.onLanguageChanged(true);
                  },
                ),
                const SizedBox(height: 8),
                _settingsOption(
                  icon: Icons.translate_rounded,
                  title: 'English',
                  selected: !widget.isArabic,
                  onTap: () {
                    if (widget.isArabic) widget.onLanguageChanged(false);
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          if (widget.localData != null) ...[
            // Alert settings, bound to SettingsRepository.
            SectionHeader(tr('إعدادات التنبيه', 'Alert settings')),
            AlertSettingsSection(
              settings: widget.localData!.settings,
              isDark: widget.isDark,
              isArabic: widget.isArabic,
            ),

            const SizedBox(height: 24),

            // Emergency contacts
            SectionHeader(tr('جهات اتصال الطوارئ', 'Emergency contacts')),
            _settingsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _settingsHeader(
                    Icons.contacts_rounded,
                    tr('جهات اتصال الطوارئ', 'Emergency contacts'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'أضف حتى 5 جهات نشطة. الأولوية تحدد ترتيب إرسال التنبيه.',
                      'Add up to 5 active contacts. Priority decides alert order.',
                    ),
                    style: TextStyle(
                      color: p.textMuted,
                      fontSize: 12.5,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const ValueKey('emergency_contacts_tile'),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => EmergencyContactsScreen(
                              localData: widget.localData!,
                              isDark: widget.isDark,
                              isArabic: widget.isArabic,
                            ),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(AppRadius.tile),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: p.safeSoft,
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                          border: Border.all(
                            color: p.safe.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.people_alt_outlined,
                              color: p.safe,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                tr('إدارة جهات الاتصال', 'Manage contacts'),
                                style: TextStyle(
                                  color: p.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Icon(
                              widget.isArabic
                                  ? Icons.chevron_left_rounded
                                  : Icons.chevron_right_rounded,
                              color: p.safe,
                              size: 22,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),
          ],

          // About
          SectionHeader(tr('حول التطبيق', 'About')),
          _settingsCard(
            child: Column(
              children: [
                const SizedBox(height: 4),
                IconBadge(
                  icon: Icons.directions_car_rounded,
                  color: p.safe,
                  size: 68,
                  radius: 22,
                ),
                const SizedBox(height: 14),
                Text(
                  'Risk Drive',
                  style: TextStyle(
                    color: p.text,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr(
                    'نظام ذكي لمراقبة القيادة واكتشاف الحوادث',
                    'Smart driving monitoring and accident detection',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                StatusPill(
                  label: tr('الإصدار 1.0.0', 'Version 1.0.0'),
                  color: p.safe,
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingsCard({required Widget child}) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: child,
    );
  }

  Widget _settingsHeader(IconData icon, String title) {
    return Row(
      children: [
        IconBadge(icon: icon, color: p.safe, size: 38, iconSize: 21),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: p.text,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  /// Dark/Light choice with a miniature preview of the target theme.
  Widget _themeTile({
    required String title,
    required IconData icon,
    required AppPalette preview,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.tile + 2),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected ? p.safeSoft : p.surfaceRaised,
                borderRadius: BorderRadius.circular(AppRadius.tile + 2),
                border: Border.all(
                  color: selected ? p.safe : Colors.transparent,
                  width: 1.6,
                ),
              ),
              child: Column(
                children: [
                  // Mini preview of the target theme.
                  Container(
                    height: 74,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: preview.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: preview.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 7,
                          decoration: BoxDecoration(
                            color: preview.text.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: preview.surface,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: preview.border),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: preview.safe,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Container(
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: preview.textMuted
                                          .withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(3),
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
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 18,
                        color: selected ? p.safe : p.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        title,
                        style: TextStyle(
                          color: selected ? p.text : p.textMuted,
                          fontSize: 13.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _settingsOption({
    required IconData icon,
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.tile),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: selected ? p.safeSoft : p.surfaceRaised,
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(
                  color: selected ? p.safe : Colors.transparent,
                  width: 1.4,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    icon,
                    color: selected ? p.safe : p.textMuted,
                    size: 21,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 14.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      key: ValueKey(selected),
                      color: selected ? p.safe : p.textMuted,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
