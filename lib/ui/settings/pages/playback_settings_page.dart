import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_settings_page.dart';
import '../settings_kit.dart';
import '../../../core/theme.dart';
import '../../../l10n/app_strings.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';

class PlaybackSettingsPage extends ConsumerWidget {
  const PlaybackSettingsPage({super.key});

  static const _fitChoices = <BoxFit>[
    BoxFit.contain,
    BoxFit.cover,
    BoxFit.fill,
    BoxFit.fitWidth,
    BoxFit.fitHeight,
  ];

  static const _audioLanguages = <String>['auto', 'ar', 'en', 'ku'];

  /// Subtitle text colours offered in the picker.
  static const _subtitleColors = <int>[0xFFFFFFFF, 0xFFFFFF00, 0xFF00FFFF];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);
    final reduceMotion = uiSettings.reduceMotion;

    void apply(AppSettingsData next) {
      ref.read(appUiSettingsProvider.notifier).apply(next);
    }

    return BaseSettingsPage(
      title: s.sectionPlayback,
      subtitle: s.sectionPlaybackSub,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          SettingsStyle.pagePadding,
          16,
          SettingsStyle.pagePadding,
          32,
        ),
        children: [
          // ── Player behaviour ────────────────────────────────────────────
          SettingsEntrance(
            index: 0,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.settingsGroupPlayer, accent: accent),
          ),
          SettingsEntrance(
            index: 1,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SettingsSwitchTile(
                    title: s.keepScreenOnTitle,
                    subtitle: s.keepScreenOnSub,
                    value: uiSettings.keepScreenOnWhilePlaying,
                    accent: accent,
                    icon: Icons.lightbulb_outline_rounded,
                    iconColor: const Color(0xFFFFD60A),
                    onChanged: (v) => apply(uiSettings.copyWith(keepScreenOnWhilePlaying: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.autoHideTitle,
                    subtitle: s.autoHideSub,
                    value: uiSettings.autoHidePlayerControls,
                    accent: accent,
                    icon: Icons.visibility_off_outlined,
                    iconColor: const Color(0xFFBF5AF2),
                    onChanged: (v) => apply(uiSettings.copyWith(autoHidePlayerControls: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.clockTitle,
                    subtitle: s.clockSub,
                    value: uiSettings.showOnScreenClock,
                    accent: accent,
                    icon: Icons.schedule_rounded,
                    iconColor: const Color(0xFF0A84FF),
                    onChanged: (v) => apply(uiSettings.copyWith(showOnScreenClock: v)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Subtitles ───────────────────────────────────────────────────
          SettingsEntrance(
            index: 2,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.sectionSubtitles, accent: accent),
          ),
          SettingsEntrance(
            index: 3,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.only(top: 4, bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsSliderTile(
                    label: s.subtitleFontSize,
                    value: uiSettings.subtitleFontSize,
                    min: 10,
                    max: 40,
                    accent: accent,
                    valueLabel: '${uiSettings.subtitleFontSize.round()} pt',
                    onChanged: (v) => apply(uiSettings.copyWith(subtitleFontSize: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.subtitleColor,
                          style: const TextStyle(
                            color: SettingsStyle.title,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (final value in _subtitleColors) ...[
                              _ColorDot(
                                color: Color(value),
                                selected: uiSettings.subtitleColor == value,
                                accent: accent,
                                onTap: () => apply(uiSettings.copyWith(subtitleColor: value)),
                              ),
                              if (value != _subtitleColors.last) const SizedBox(width: 14),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const SettingsRowDivider(indent: 14),
                  const SizedBox(height: 14),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.subtitleBgOpacity,
                          style: const TextStyle(
                            color: SettingsStyle.title,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _BgChoice(
                              color: const Color(0x00000000),
                              label: s.subtitleBgOff,
                              selected: uiSettings.subtitleBgColor == 0x00000000,
                              accent: accent,
                              onTap: () => apply(uiSettings.copyWith(subtitleBgColor: 0x00000000)),
                            ),
                            const SizedBox(width: 12),
                            _BgChoice(
                              color: const Color(0x73000000),
                              label: s.subtitleBgSemi,
                              selected: uiSettings.subtitleBgColor == 0x73000000,
                              accent: accent,
                              onTap: () => apply(uiSettings.copyWith(subtitleBgColor: 0x73000000)),
                            ),
                            const SizedBox(width: 12),
                            _BgChoice(
                              color: const Color(0xFF000000),
                              label: s.subtitleBgSolid,
                              selected: uiSettings.subtitleBgColor == 0xFF000000,
                              accent: accent,
                              onTap: () => apply(uiSettings.copyWith(subtitleBgColor: 0xFF000000)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  // Live preview of the chosen look.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: Colors.black.withValues(alpha: 0.45),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0x1AFFFFFF), Color(0x00000000)],
                        ),
                      ),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: Color(uiSettings.subtitleBgColor),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            s.subtitleSample,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(uiSettings.subtitleColor),
                              fontSize: uiSettings.subtitleFontSize,
                              fontWeight: FontWeight.w700,
                              shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Video ───────────────────────────────────────────────────────
          SettingsEntrance(
            index: 4,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.sectionVideo, accent: accent),
          ),
          SettingsEntrance(
            index: 5,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.videoFitCaption,
                    style: const TextStyle(
                      color: SettingsStyle.caption,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SettingsChipGroup<BoxFit>(
                    options: _fitChoices,
                    value: uiSettings.videoFit,
                    accent: accent,
                    labelOf: s.fitLabel,
                    onSelected: (fit) => apply(uiSettings.copyWith(videoFit: fit)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Network ─────────────────────────────────────────────────────
          SettingsEntrance(
            index: 6,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.sectionPlaybackNetwork, accent: accent),
          ),
          SettingsEntrance(
            index: 7,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SettingsSwitchTile(
                    title: s.hardwareAccel,
                    subtitle: s.hardwareAccelSub,
                    value: uiSettings.hardwareAcceleration,
                    accent: accent,
                    icon: Icons.memory_rounded,
                    iconColor: const Color(0xFF30D158),
                    onChanged: (v) => apply(uiSettings.copyWith(hardwareAcceleration: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.dataSaver,
                    subtitle: s.dataSaverSub,
                    value: uiSettings.dataSaverMode,
                    accent: accent,
                    icon: Icons.data_saver_on_rounded,
                    iconColor: const Color(0xFF64D2FF),
                    onChanged: (v) => apply(uiSettings.copyWith(dataSaverMode: v)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Buffer ──────────────────────────────────────────────────────
          SettingsEntrance(
            index: 8,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.bufferTitle, accent: accent),
          ),
          SettingsEntrance(
            index: 9,
            reduceMotion: reduceMotion,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Text(
                    s.bufferSub,
                    style: const TextStyle(
                      color: SettingsStyle.caption,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
                SettingsCard(
                  accent: accent,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final level in BufferLevel.values) ...[
                        SettingsChoiceTile(
                          title: _bufferLabel(s, level),
                          subtitle: _bufferDescription(level),
                          selected: uiSettings.bufferLevel == level,
                          accent: accent,
                          onTap: () => apply(uiSettings.copyWith(bufferLevel: level)),
                        ),
                        if (level != BufferLevel.values.last) const SettingsRowDivider(indent: 14),
                      ],
                      SettingsNote(text: s.bufferNote),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Info card ───────────────────────────────────────────────────
          SettingsEntrance(
            index: 10,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: SettingsSliderTile(
                label: s.infoCardTitle,
                value: uiSettings.infoCardSeconds.toDouble(),
                min: 1,
                max: 30,
                divisions: 29,
                accent: accent,
                valueLabel: s.infoCardSeconds(uiSettings.infoCardSeconds),
                onChanged: (v) => apply(uiSettings.copyWith(infoCardSeconds: v.round())),
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Audio language ──────────────────────────────────────────────
          SettingsEntrance(
            index: 11,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.audioLangTitle, accent: accent),
          ),
          SettingsEntrance(
            index: 12,
            reduceMotion: reduceMotion,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Text(
                    s.audioLangSub,
                    style: const TextStyle(
                      color: SettingsStyle.caption,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
                SettingsCard(
                  accent: accent,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final lang in _audioLanguages) ...[
                        SettingsChoiceTile(
                          title: _audioLangLabel(s, lang),
                          selected: uiSettings.audioLanguage == lang,
                          accent: accent,
                          onTap: () => apply(uiSettings.copyWith(audioLanguage: lang)),
                        ),
                        if (lang != _audioLanguages.last) const SettingsRowDivider(indent: 14),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          // ── Watching habits ─────────────────────────────────────────────
          SettingsEntrance(
            index: 13,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.settingsGroupWatching, accent: accent),
          ),
          SettingsEntrance(
            index: 14,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SettingsSwitchTile(
                    title: s.stillWatchingTitle,
                    subtitle: s.stillWatchingSub,
                    value: uiSettings.stillWatching,
                    accent: accent,
                    icon: Icons.visibility_rounded,
                    iconColor: const Color(0xFFFF9F0A),
                    onChanged: (v) => apply(uiSettings.copyWith(stillWatching: v)),
                  ),
                  const SettingsRowDivider(indent: 14),
                  SettingsSwitchTile(
                    title: s.resumeLastChannelTitle,
                    subtitle: s.resumeLastChannelSub,
                    value: uiSettings.resumeLastChannel,
                    accent: accent,
                    icon: Icons.history_rounded,
                    iconColor: const Color(0xFFBF5AF2),
                    onChanged: (v) => apply(uiSettings.copyWith(resumeLastChannel: v)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _bufferLabel(AppStrings s, BufferLevel level) {
    return switch (level) {
      BufferLevel.low => s.bufferLow,
      BufferLevel.normal => s.bufferNormal,
      BufferLevel.high => s.bufferHigh,
    };
  }

  String _bufferDescription(BufferLevel level) {
    return switch (level) {
      BufferLevel.low => '15s start · 30s ahead',
      BufferLevel.normal => '32s start · 64s ahead',
      BufferLevel.high => '60s start · 120s ahead',
    };
  }

  String _audioLangLabel(AppStrings s, String lang) {
    return switch (lang) {
      'ar' => s.audioLangArabic,
      'en' => s.audioLangEnglish,
      'ku' => s.audioLangKurdish,
      _ => s.audioLangAuto,
    };
  }
}

/// Round colour swatch used for the subtitle text colour.
class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.18),
            width: selected ? 3 : 1,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: accent.withValues(alpha: 0.45),
                blurRadius: 14,
                spreadRadius: -3,
              ),
          ],
        ),
        child: selected
            ? Icon(
                Icons.check_rounded,
                size: 20,
                color: color.computeLuminance() > 0.6 ? Colors.black87 : Colors.white,
              )
            : null,
      ),
    );
  }
}

/// Background-opacity option with its label underneath.
class _BgChoice extends StatelessWidget {
  const _BgChoice({
    required this.color,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: color,
                border: Border.all(
                  color: selected ? accent : Colors.white.withValues(alpha: 0.18),
                  width: selected ? 2 : 1,
                ),
                boxShadow: [
                  if (selected)
                    BoxShadow(
                      color: accent.withValues(alpha: 0.32),
                      blurRadius: 14,
                      spreadRadius: -4,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                color: selected ? Colors.white : SettingsStyle.caption,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
