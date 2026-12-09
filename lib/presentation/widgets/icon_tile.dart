import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';

/// An icon on a tinted rounded square — the 12/2026 redesign's way of marking
/// a row, a setting or an empty screen.
///
/// A bare grey glyph at the start of a row was the other half of why the app
/// read as old: every row looked like every other. The tint carries meaning,
/// so it is a choice from a closed set, not a free colour.
enum IconTileTone {
  /// The ordinary case: green ink on the green wash.
  brand,

  /// Something that cannot simply be undone (delete, sign out).
  danger,

  /// Settings that are about the app rather than about a car.
  neutral,
}

/// (background, glyph) for [IconTileTone.danger] in the current theme.
(Color, Color) dangerColors(BuildContext context) {
  final c = context.colors;
  return Theme.of(context).brightness == Brightness.light
      ? (c.errorRed, c.onBrand)
      : (c.errorBg, c.errorRed);
}

class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    this.icon,
    this.child,
    this.tone = IconTileTone.brand,
    this.size = 34,
  }) : assert(icon != null || child != null);

  final IconData? icon;

  /// Drawn instead of [icon] when the mark isn't a Material glyph.
  final Widget? child;
  final IconTileTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg) = switch (tone) {
      IconTileTone.brand => (c.tealLight, c.tealText2),
      // Light: red fill, white glyph — the red glyph on the pink wash was
      // 2.98:1, under the 3:1 a graphic needs. Dark is the reverse: white on
      // the dark theme's lighter red is 2.5:1, red on its dark wash is fine.
      IconTileTone.danger => dangerColors(context),
      // Not `background`: on a white card that is all but white, and the
      // tile vanished.
      IconTileTone.neutral => (c.cardBorder.withValues(alpha: 0.7), c.textMuted),
    };
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        // A squircle-ish corner: about 30% of the side reads as an app tile,
        // half would read as a circle again.
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: child ?? Icon(icon, size: size * 0.53, color: fg),
    );
  }
}

/// The larger mark at the top of an empty or signed-out screen: the brand
/// green, filled, with a white glyph. A pale circle with a green outline icon
/// was what these screens had, and it read as a placeholder.
class HeroIcon extends StatelessWidget {
  const HeroIcon({super.key, this.icon, this.child, this.size = 76})
      : assert(icon != null || child != null);

  final IconData? icon;
  final Widget? child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [c.teal, c.tealFill],
        ),
        boxShadow: [
          BoxShadow(
            color: c.tealFill.withValues(alpha: 0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: child ?? Icon(icon, size: size * 0.46, color: c.onBrand),
    );
  }
}
