import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_settings_page.dart';
import '../settings_kit.dart';
import '../../../core/theme.dart';
import '../../../core/baz_theme.dart';
import '../../../l10n/app_strings.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';

class ThemeSettingsPage extends ConsumerWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);
    final reduceMotion = uiSettings.reduceMotion;

    return BaseSettingsPage(
      title: s.sectionInterface,
      subtitle: s.sectionInterfaceSub,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          SettingsStyle.pagePadding,
          16,
          SettingsStyle.pagePadding,
          32,
        ),
        children: [
          SettingsEntrance(
            index: 0,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(
              label: s.sectionGradientTheme,
              accent: accent,
            ),
          ),
          SettingsEntrance(
            index: 1,
            reduceMotion: reduceMotion,
            child: Text(
              s.gradientThemeCaption,
              style: const TextStyle(
                color: SettingsStyle.caption,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SettingsEntrance(
            index: 2,
            reduceMotion: reduceMotion,
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                childAspectRatio: 1.16,
              ),
              itemCount: AppGradientPreset.values.length,
              itemBuilder: (context, index) {
                final preset = AppGradientPreset.values[index];
                return _ThemeCard(
                  preset: preset,
                  title: gradientPresetLabel(preset, s),
                  isSelected: uiSettings.gradientPreset == preset,
                  onTap: () {
                    ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(gradientPreset: preset));
                  },
                );
              },
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),
          SettingsEntrance(
            index: 3,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: 'Baz Theme', accent: accent),
          ),
          SettingsEntrance(
            index: 4,
            reduceMotion: reduceMotion,
            child: Text(
              'Liquid Glass colours from Baz 3.1. Turn it on to swap the accent '
              'for one of six palettes.',
              style: const TextStyle(
                color: SettingsStyle.caption,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SettingsEntrance(
            index: 5,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SettingsSwitchTile(
                    title: 'Use Baz theme',
                    subtitle: 'Colours, ink and glass from Baz',
                    value: uiSettings.useBazTheme,
                    accent: accent,
                    icon: Icons.brightness_6_rounded,
                    iconColor: const Color(0xFFFFB020),
                    onChanged: (v) => ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(useBazTheme: v)),
                  ),
                  if (uiSettings.useBazTheme) ...[
                    const SettingsRowDivider(indent: 14),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final p in BazPalette.values)
                            _BazPaletteChip(
                              palette: p,
                              isSelected: uiSettings.bazPalette == p,
                              onTap: () => ref
                                  .read(appUiSettingsProvider.notifier)
                                  .apply(uiSettings.copyWith(bazPalette: p)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),
          SettingsEntrance(
            index: 6,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.settingsGroupBehaviour, accent: accent),
          ),
          SettingsEntrance(
            index: 4,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SettingsSwitchTile(
                    title: s.reduceMotionTitle,
                    subtitle: s.reduceMotionSub,
                    value: uiSettings.reduceMotion,
                    accent: accent,
                    icon: Icons.animation_rounded,
                    iconColor: const Color(0xFFBF5AF2),
                    onChanged: (v) => ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(reduceMotion: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.clock12Title,
                    subtitle: s.clock12Sub,
                    value: uiSettings.clock12h,
                    accent: accent,
                    icon: Icons.schedule_rounded,
                    iconColor: const Color(0xFF0A84FF),
                    onChanged: (v) => ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(clock12h: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.resolutionBadgeTitle,
                    subtitle: s.resolutionBadgeSub,
                    value: uiSettings.showResolutionBadge,
                    accent: accent,
                    icon: Icons.hd_rounded,
                    iconColor: const Color(0xFFFF9F0A),
                    onChanged: (v) => ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(showResolutionBadge: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.doubleBackTitle,
                    subtitle: s.doubleBackSub,
                    value: uiSettings.doubleBackToExit,
                    accent: accent,
                    icon: Icons.keyboard_double_arrow_left_rounded,
                    iconColor: const Color(0xFF30D158),
                    onChanged: (v) => ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(doubleBackToExit: v)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  final AppGradientPreset preset;
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  const _ThemeCard({
    required this.preset,
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accentColor(preset);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        focusColor: Colors.white.withValues(alpha: 0.15),
        hoverColor: Colors.white.withValues(alpha: 0.1),
        splashColor: accent.withValues(alpha: 0.14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutQuart,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: AppTheme.shellGradient(preset),
            border: Border.all(
              color: isSelected ? accent : Colors.white.withValues(alpha: 0.10),
              width: isSelected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Diagonal accent wash so the card reads as a gradient swatch.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withValues(alpha: isSelected ? 0.34 : 0.22),
                        Colors.transparent,
                        accent.withValues(alpha: 0.06),
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                        const Spacer(),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: isSelected ? 1 : 0,
                          child: Icon(Icons.check_circle_rounded, color: accent, size: 22),
                        ),
                      ],
                    ),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isSelected ? Colors.white : Colors.white70,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 14,
                        height: 1.2,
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
}

/// A Baz accent swatch: the colour straddling its dark and light stops, with a
/// ring on the selected one.
class _BazPaletteChip extends StatelessWidget {
  final BazPalette palette;
  final bool isSelected;
  final VoidCallback onTap;

  const _BazPaletteChip({
    required this.palette,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = palette.darkAccent;
    final light = palette.lightAccent;

    return Semantics(
      button: true,
      selected: isSelected,
      label: palette.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutQuart,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? dark : Colors.white.withValues(alpha: 0.10),
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [dark, light]),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  palette.label,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
