import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_settings_page.dart';
import '../settings_kit.dart';
import '../../../core/theme.dart';
import '../../../l10n/app_strings.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';

class LanguageSettingsPage extends ConsumerWidget {
  const LanguageSettingsPage({super.key});

  /// Code, native name and two-letter badge for each supported language.
  static const _languages = <_LanguageOption>[
    _LanguageOption(code: 'ckb', glyph: 'ک'),
    _LanguageOption(code: 'kmr', glyph: 'K'),
    _LanguageOption(code: 'ar', glyph: 'ع'),
    _LanguageOption(code: 'en', glyph: 'A'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);

    return BaseSettingsPage(
      title: s.sectionLanguage,
      subtitle: s.sectionLanguageSub,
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
            reduceMotion: uiSettings.reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final option in _languages) ...[
                    SettingsChoiceTile(
                      title: _titleFor(s, option.code),
                      selected: uiLocale.languageCode == option.code,
                      accent: accent,
                      leading: _LanguageGlyph(glyph: option.glyph, accent: accent),
                      onTap: () => ref.read(appLocaleProvider.notifier).setLocale(Locale(option.code)),
                    ),
                    if (option != _languages.last) const SettingsRowDivider(indent: 14),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),
          SettingsEntrance(
            index: 1,
            reduceMotion: uiSettings.reduceMotion,
            child: SettingsCard(
              accent: accent,
              child: SettingsNote(text: s.sectionLanguageSub, icon: Icons.language_rounded),
            ),
          ),
        ],
      ),
    );
  }

  String _titleFor(AppStrings s, String code) {
    return switch (code) {
      'ckb' => s.langKurdishSorani,
      'kmr' => s.langKurdishKurmanji,
      'ar' => s.langArabic,
      _ => s.langEnglish,
    };
  }
}

class _LanguageOption {
  const _LanguageOption({required this.code, required this.glyph});

  final String code;
  final String glyph;
}

/// Round badge carrying one letter of the language, so the list reads at a
/// glance without flag emoji (which render inconsistently on Android).
class _LanguageGlyph extends StatelessWidget {
  const _LanguageGlyph({required this.glyph, required this.accent});

  final String glyph;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.30),
            accent.withValues(alpha: 0.10),
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.34), width: 1),
      ),
      child: Text(
        glyph,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
