import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme.dart';
import '../../../providers/ui_settings_provider.dart';
import '../settings_kit.dart';

/// Shell shared by every settings sub-page.
///
/// Draws the backdrop, the blurred app bar and two soft accent blooms, then
/// hands the remaining space to [child].
class BaseSettingsPage extends ConsumerWidget {
  final String title;
  final Widget child;

  /// Optional line under the title in the app bar.
  final String? subtitle;

  const BaseSettingsPage({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);

    return Scaffold(
      backgroundColor: AppTheme.backgroundBlack,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: AppBar(
              backgroundColor: Colors.black.withValues(alpha: 0.55),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              titleSpacing: 0,
              leading: _SettingsBackButton(accent: accent),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                      letterSpacing: 0.4,
                      color: Colors.white,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SettingsStyle.caption,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        accent.withValues(alpha: 0.45),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: AppTheme.settingsBackdropGradient(uiSettings.gradientPreset),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -110,
              right: -90,
              child: SettingsGlow(color: accent, size: 320, strength: 0.13),
            ),
            Positioned(
              bottom: -140,
              left: -110,
              child: SettingsGlow(color: accent, size: 340, strength: 0.07),
            ),
            SafeArea(
              bottom: false,
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// Circular glass back button.
class _SettingsBackButton extends StatelessWidget {
  const _SettingsBackButton({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: accent.withValues(alpha: 0.22), width: 1),
        ),
        child: Material(
          color: Colors.white.withValues(alpha: 0.06),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.maybePop(context),
            child: const SizedBox(
              width: 38,
              height: 38,
              child: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 19),
            ),
          ),
        ),
      ),
    );
  }
}
