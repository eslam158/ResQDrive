part of '../main.dart';

extension _ReusableWidgetsExtension on _MainScreenState {
  /// Card surface shared by the legacy helpers below.
  BoxDecoration get modernCardDecoration => BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: p.border),
        boxShadow: [
          BoxShadow(
            color: p.shadow.withValues(alpha: p.isDark ? 0.22 : 0.07),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      );

  Widget pageTitle(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: p.text,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: TextStyle(color: p.textMuted, fontSize: 14, height: 1.5),
        ),
      ],
    );
  }

  Widget settingsSectionTitle(String title) => SectionHeader(title);

  /// Compact stat tile: tinted icon badge, muted label, bold value.
  Widget infoCard(
    IconData icon,
    String title,
    String value,
    Color iconColor,
  ) {
    return Semantics(
      container: true,
      label: title,
      value: value,
      child: ExcludeSemantics(
        child: AppCard(
          padding: const EdgeInsets.all(16),
          radius: AppRadius.card - 4,
          child: Row(
            children: [
              IconBadge(icon: icon, color: iconColor, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 15.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tappable shortcut tile.
  Widget quickButton(
    IconData icon,
    String title,
    VoidCallback onTap, {
    String? subtitle,
    Color? color,
  }) {
    final tint = color ?? p.safe;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
      radius: AppRadius.card - 4,
      child: Row(
        children: [
          IconBadge(icon: icon, color: tint, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textMuted, fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          Icon(
            widget.isArabic
                ? Icons.chevron_left_rounded
                : Icons.chevron_right_rounded,
            color: p.textMuted,
            size: 22,
          ),
        ],
      ),
    );
  }
}
