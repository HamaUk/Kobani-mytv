import 'package:flutter/material.dart';

/// BRUSK 4K brand mark.
///
/// The wordmark comes from the owner's own artwork
/// (`assets/images/brusk_wordmark.png`) instead of gradient text. The file is
/// white-on-transparent, which is exactly how the logo is meant to sit on the
/// app's dark background, so it is drawn as supplied — no shader or tint.
class KobaniWordmark extends StatelessWidget {
  const KobaniWordmark({
    super.key,
    this.height = 40,
    this.twoLine = false,
  });

  /// Rendered height of the mark.
  final double height;

  /// Retained for the two-line call sites. The artwork is the wide lockup, so
  /// it is always drawn on one line.
  final bool twoLine;

  /// Intrinsic aspect ratio of the wordmark artwork (1600 x 434, tightly
  /// cropped with a hairline transparent frame). Kept in sync with the asset
  /// so [height] alone decides the size.
  static const double _aspect = 1600 / 434;

  @override
  Widget build(BuildContext context) {
    final Widget mark = SizedBox(
      height: height,
      width: height * _aspect,
      child: Image.asset(
        'assets/images/brusk_wordmark.png',
        height: height,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        filterQuality: FilterQuality.high,
        // If the asset ever fails to load, the plain text mark keeps the UI
        // usable instead of throwing.
        errorBuilder: (context, error, stackTrace) => Text(
          'BRUSK 4K',
          style: TextStyle(
            fontSize: height * 0.72,
            fontWeight: FontWeight.w900,
            letterSpacing: height * 0.06,
            color: Colors.white,
            height: 1.0,
          ),
        ),
      ),
    );

    // The lockup is ~3.7:1, so the requested height can be wider than the slot
    // it sits in (the landscape rail is only 100 px wide). FittedBox shrinks
    // it to fit that slot, and still reports the child's intrinsic height so
    // the IntrinsicHeight in the rail keeps working.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: mark,
    );
  }
}
