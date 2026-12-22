import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../l10n/app_strings.dart';

/// Localized name of a backdrop gradient preset.
///
/// The preset enum is shared by the settings screens; keeping the label here
/// stops the theme page and the summary card from drifting apart.
String gradientPresetLabel(AppGradientPreset preset, AppStrings s) {
  return switch (preset) {
    AppGradientPreset.classic => s.gradientClassic,
    AppGradientPreset.ocean => s.gradientOcean,
    AppGradientPreset.goldSunset => s.gradientGold,
    AppGradientPreset.violetHaze => s.gradientViolet,
    AppGradientPreset.emberGlow => s.gradientEmber,
    AppGradientPreset.emeraldForest => 'Emerald Forest',
    AppGradientPreset.cyberpunk => 'Cyberpunk',
    AppGradientPreset.midnightBlue => 'Midnight Blue',
  };
}

/// Visual tokens shared by every screen in the settings section.
///
/// The settings pages used to each invent their own paddings, radii and
/// colours. Keeping them here means a single change restyles the whole
/// section and the pages stay consistent.
class SettingsStyle {
  const SettingsStyle._();

  /// Corner radius of a grouped card.
  static const double cardRadius = 22;

  /// Corner radius of a tappable row (used for its ink splash).
  static const double tileRadius = 16;

  /// Corner radius of the square icon chip in front of a row.
  static const double iconRadius = 13;

  /// Horizontal padding of a page.
  static const double pagePadding = 20;

  /// Vertical gap between two groups.
  static const double sectionGap = 24;

  /// Hairline that separates rows inside one card.
  static const Color hairline = Color(0x14FFFFFF);

  /// Outer edge of a card.
  static const Color cardEdge = Color(0x1AFFFFFF);

  /// Colour of a title.
  static const Color title = Colors.white;

  /// Colour of a subtitle.
  static const Color subtitle = Color(0x99FFFFFF);

  /// Colour of a caption / helper text.
  static const Color caption = Color(0x73FFFFFF);
}

/// Rounded, blurred card that groups related settings rows.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.accent,
    this.blur = 18,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// When set, a soft coloured glow is painted under the card.
  final Color? accent;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SettingsStyle.cardRadius);
    final glow = accent;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (glow != null)
            BoxShadow(
              color: glow.withValues(alpha: 0.10),
              blurRadius: 30,
              spreadRadius: -8,
              offset: const Offset(0, 12),
            ),
          const BoxShadow(
            color: Color(0x66000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: SettingsStyle.cardEdge, width: 1),
              // A single gradient does both jobs: a faint top-left highlight
              // over a dark translucent base. (BoxDecoration cannot take a
              // colour and a gradient at the same time.)
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0x1FFFFFFF),
                  Color(0x0AFFFFFF),
                  Color(0x66000000),
                ],
                stops: [0.0, 0.28, 1.0],
              ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Uppercase group label with a glowing accent tick.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    super.key,
    required this.label,
    required this.accent,
    this.trailing,
    this.topPadding = 0,
  });

  final String label;
  final Color accent;
  final Widget? trailing;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding, bottom: 10, left: 4, right: 4),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 15,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.65),
                  blurRadius: 9,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xA6FFFFFF),
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Thin divider between two rows of the same card.
class SettingsRowDivider extends StatelessWidget {
  const SettingsRowDivider({super.key, this.indent = 16});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: indent),
      child: const Divider(
        height: 1,
        thickness: 1,
        color: SettingsStyle.hairline,
      ),
    );
  }
}

/// Square gradient chip holding the row's icon.
class SettingsIconChip extends StatelessWidget {
  const SettingsIconChip({
    super.key,
    this.icon,
    this.iconAsset,
    required this.color,
    this.size = 42,
  });

  final IconData? icon;

  /// Flixy asset used by a few legacy rows; tinted white like [icon].
  final String? iconAsset;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(SettingsStyle.iconRadius);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.34),
            color.withValues(alpha: 0.12),
          ],
        ),
        border: Border.all(color: color.withValues(alpha: 0.38), width: 1),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.24),
            blurRadius: 16,
            spreadRadius: -5,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: iconAsset != null
          ? Image.asset(
              iconAsset!,
              width: size * 0.5,
              height: size * 0.5,
              color: Colors.white,
            )
          : Icon(icon ?? Icons.tune_rounded, size: size * 0.5, color: Colors.white),
    );
  }
}

/// Row that pushes another settings screen.
class SettingsNavTile extends StatefulWidget {
  const SettingsNavTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.accent,
    this.icon,
    this.iconAsset,
    this.iconColor,
    this.badge,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color accent;
  final IconData? icon;
  final String? iconAsset;

  /// Defaults to [accent] when omitted.
  final Color? iconColor;

  /// Small pill rendered before the chevron, e.g. the current value.
  final String? badge;

  /// Replaces the chevron — used for a progress spinner while an action runs.
  final Widget? trailing;

  @override
  State<SettingsNavTile> createState() => _SettingsNavTileState();
}

class _SettingsNavTileState extends State<SettingsNavTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final chipColor = widget.iconColor ?? widget.accent;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(SettingsStyle.tileRadius),
        splashColor: widget.accent.withValues(alpha: 0.12),
        highlightColor: widget.accent.withValues(alpha: 0.07),
        focusColor: widget.accent.withValues(alpha: 0.12),
        onHighlightChanged: (v) {
          if (_pressed != v) setState(() => _pressed = v);
        },
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                SettingsIconChip(
                  icon: widget.icon,
                  iconAsset: widget.iconAsset,
                  color: chipColor,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SettingsStyle.title,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SettingsStyle.subtitle,
                          fontSize: 12.5,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.badge != null) ...[
                  const SizedBox(width: 8),
                  SettingsPill(label: widget.badge!, accent: widget.accent),
                ],
                const SizedBox(width: 8),
                widget.trailing ??
                    Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white.withValues(alpha: 0.34),
                      size: 22,
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small rounded label.
class SettingsPill extends StatelessWidget {
  const SettingsPill({super.key, required this.label, required this.accent});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.32), width: 1),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: accent.withValues(alpha: 0.95),
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Row with a switch. The whole row is tappable.
class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.accent,
    this.icon,
    this.iconColor,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color accent;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(SettingsStyle.tileRadius),
        splashColor: accent.withValues(alpha: 0.10),
        highlightColor: accent.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              if (icon != null) ...[
                SettingsIconChip(
                  icon: icon,
                  color: iconColor ?? accent,
                  size: 38,
                ),
                const SizedBox(width: 13),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SettingsStyle.title,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SettingsStyle.subtitle,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
                activeThumbColor: accent,
                activeTrackColor: accent.withValues(alpha: 0.42),
                inactiveThumbColor: const Color(0xFFB9B9B9),
                inactiveTrackColor: Colors.white.withValues(alpha: 0.10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selectable row with an animated radio indicator.
class SettingsChoiceTile extends StatelessWidget {
  const SettingsChoiceTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    required this.accent,
    this.subtitle,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Color accent;

  /// Optional widget shown before the text (e.g. a flag or a glyph).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SettingsStyle.tileRadius),
        splashColor: accent.withValues(alpha: 0.10),
        highlightColor: accent.withValues(alpha: 0.06),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(SettingsStyle.tileRadius),
            color: selected ? accent.withValues(alpha: 0.10) : Colors.transparent,
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected ? accent : SettingsStyle.title,
                        fontSize: 14.5,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SettingsStyle.subtitle,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
                  border: Border.all(
                    color: selected ? accent : Colors.white.withValues(alpha: 0.26),
                    width: selected ? 2 : 1.5,
                  ),
                  boxShadow: [
                    if (selected)
                      BoxShadow(
                        color: accent.withValues(alpha: 0.40),
                        blurRadius: 12,
                        spreadRadius: -3,
                      ),
                  ],
                ),
                child: AnimatedScale(
                  scale: selected ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutBack,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wrapping group of selectable chips — used where a radio list would be
/// too tall (video fit, language picker, ...).
class SettingsChipGroup<T> extends StatelessWidget {
  const SettingsChipGroup({
    super.key,
    required this.options,
    required this.value,
    required this.onSelected,
    required this.accent,
    required this.labelOf,
  });

  final List<T> options;
  final T value;
  final ValueChanged<T> onSelected;
  final Color accent;
  final String Function(T) labelOf;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final option in options)
          _SettingsChip(
            label: labelOf(option),
            selected: option == value,
            accent: accent,
            onTap: () => onSelected(option),
          ),
      ],
    );
  }
}

class _SettingsChip extends StatelessWidget {
  const _SettingsChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashColor: accent.withValues(alpha: 0.12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: selected
                ? accent.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.05),
            border: Border.all(
              color: selected ? accent : Colors.white.withValues(alpha: 0.12),
              width: selected ? 1.6 : 1,
            ),
            boxShadow: [
              if (selected)
                BoxShadow(
                  color: accent.withValues(alpha: 0.28),
                  blurRadius: 14,
                  spreadRadius: -4,
                ),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? accent : SettingsStyle.title,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Labelled slider with the current value shown in a pill.
class SettingsSliderTile extends StatelessWidget {
  const SettingsSliderTile({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.accent,
    this.divisions,
    this.valueLabel,
    this.hint,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final Color accent;
  final int? divisions;

  /// Formatted current value; falls back to the raw number.
  final String? valueLabel;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SettingsStyle.title,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SettingsPill(
                label: valueLabel ?? value.toStringAsFixed(0),
                accent: accent,
              ),
            ],
          ),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 5,
              activeTrackColor: accent,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
              thumbColor: Colors.white,
              overlayColor: accent.withValues(alpha: 0.16),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
              trackShape: const RoundedRectSliderTrackShape(),
              valueIndicatorColor: accent,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                hint!,
                style: const TextStyle(
                  color: SettingsStyle.caption,
                  fontSize: 11.5,
                  height: 1.3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small informational strip shown at the bottom of a card.
class SettingsNote extends StatelessWidget {
  const SettingsNote({super.key, required this.text, this.icon = Icons.info_outline_rounded});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: Colors.white.withValues(alpha: 0.32)),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: SettingsStyle.caption,
                fontSize: 11.5,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fades and slides its child in once, staggered by [index].
///
/// Skipped entirely when [reduceMotion] is on so the setting is honoured.
class SettingsEntrance extends StatelessWidget {
  const SettingsEntrance({
    super.key,
    required this.child,
    required this.index,
    this.reduceMotion = false,
  });

  final Widget child;
  final int index;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 380 + (index * 45).clamp(0, 360)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Soft coloured bloom used as a backdrop accent.
class SettingsGlow extends StatelessWidget {
  const SettingsGlow({
    super.key,
    required this.color,
    this.size = 340,
    this.strength = 0.10,
  });

  final Color color;
  final double size;
  final double strength;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: strength),
              color.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Small labelled value used in the hero card.
class SettingsStat extends StatelessWidget {
  const SettingsStat({
    super.key,
    required this.label,
    required this.value,
    required this.accent,
    required this.icon,
  });

  final String label;
  final String value;
  final Color accent;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: accent.withValues(alpha: 0.9)),
        const SizedBox(width: 6),
        Text(
          '$label ',
          style: const TextStyle(
            color: SettingsStyle.caption,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SettingsStyle.title,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
