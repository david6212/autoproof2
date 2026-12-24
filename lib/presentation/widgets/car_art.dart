import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';

/// A drawn car, seen from the side.
///
/// Photos are off until uploads are paid for, so nearly every listing shows a
/// stand-in. That stand-in used to be a Material glyph the size of a menu
/// icon in the middle of an empty green box, and it was the largest thing on
/// the screen. It is deliberately NOBODY's car: one generic shape in the brand
/// green, never drawn in the listing's colour or body type, because a picture
/// that looked like the car would be read as the car.
class CarArt extends StatelessWidget {
  const CarArt({super.key, this.width = 180, this.onBrand = false});

  final double width;

  /// Drawn in white tints, for a deep green panel.
  final bool onBrand;

  /// The drawing's own proportions.
  static const aspect = 200 / 84;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width / aspect),
        painter: _CarPainter(
          body: onBrand ? c.onBrand.withValues(alpha: 0.92) : c.teal,
          shade: onBrand ? c.onBrand.withValues(alpha: 0.62) : c.tealFill,
          glass: onBrand ? c.tealFill : c.tealLight,
          tyre: onBrand ? c.brandDeep : c.tealDark,
          ground: Colors.black.withValues(alpha: onBrand ? 0.22 : 0.10),
        ),
      ),
    );
  }
}

/// What stands where a listing's photo would be: the drawn car on a soft wash.
class CarPlaceholder extends StatelessWidget {
  const CarPlaceholder({super.key, this.artWidth = 190});

  /// The car's width where there is room; it shrinks to fit anything smaller.
  final double artWidth;

  @override
  Widget build(BuildContext context) {
    return CarBackdrop(
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.78,
          heightFactor: 0.66,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: CarArt(width: artWidth),
          ),
        ),
      ),
    );
  }
}

/// The wash behind [CarArt]: pale at the top, the component tint at the foot,
/// so the car stands on something.
class CarBackdrop extends StatelessWidget {
  const CarBackdrop({super.key, required this.child});

  final Widget child;

  /// The two ends of the wash, for a picture area of another shape.
  static List<Color> wash(AppPalette c) => [
        c.headerTint,
        Color.alphaBlend(c.teal.withValues(alpha: 0.22), c.tealLight),
      ];

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: wash(context.colors),
        ),
      ),
      child: child,
    );
  }
}

class _CarPainter extends CustomPainter {
  const _CarPainter({
    required this.body,
    required this.shade,
    required this.glass,
    required this.tyre,
    required this.ground,
  });

  final Color body, shade, glass, tyre, ground;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200, size.height / 84);
    Paint fill(Color c) => Paint()
      ..color = c
      ..isAntiAlias = true;

    canvas.drawOval(
        const Rect.fromLTRB(10, 72, 190, 83),
        fill(ground)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));

    final shell = Path()
      ..moveTo(7, 57)
      ..cubicTo(5, 49, 8, 43, 16, 40)
      ..cubicTo(28, 36, 42, 34, 56, 32)
      ..cubicTo(68, 22, 80, 13, 96, 11)
      ..cubicTo(116, 8.5, 138, 8.5, 154, 12)
      ..cubicTo(168, 16, 178, 24, 185, 32)
      ..cubicTo(192, 36, 194, 46, 193, 58)
      ..cubicTo(193, 63, 190, 66, 185, 66)
      ..lineTo(14, 66)
      ..cubicTo(9, 66, 8, 62, 7, 57)
      ..close();
    canvas.drawPath(shell, fill(body));

    // The lower third in the deeper green, so the body has a side and a sill.
    canvas.save();
    canvas.clipPath(shell);
    canvas.drawRect(const Rect.fromLTRB(0, 55, 200, 70), fill(shade));
    canvas.restore();

    canvas.drawPath(
        Path()
          ..moveTo(66, 32)
          ..cubicTo(76, 22, 86, 16, 98, 15)
          ..lineTo(114, 14)
          ..lineTo(114, 32)
          ..close(),
        fill(glass));
    canvas.drawPath(
        Path()
          ..moveTo(119, 14)
          ..cubicTo(134, 13.4, 146, 14, 153, 16.5)
          ..cubicTo(162, 20, 169, 26, 174, 32)
          ..lineTo(119, 32)
          ..close(),
        fill(glass));

    final line = Paint()
      ..color = shade
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(116.5, 36), const Offset(116.5, 55), line);
    canvas.drawLine(const Offset(104, 40), const Offset(110, 40), line);
    canvas.drawLine(const Offset(160, 40), const Offset(166, 40), line);

    // Lamps, front and rear.
    canvas.drawRRect(
        RRect.fromLTRBR(11, 43, 22, 48, const Radius.circular(2.5)),
        fill(glass));
    canvas.drawRRect(
        RRect.fromLTRBR(186, 40, 193, 48, const Radius.circular(2.5)),
        fill(shade));

    for (final x in const [46.0, 156.0]) {
      final centre = Offset(x, 63);
      canvas.drawCircle(centre, 15.5, fill(tyre));
      canvas.drawCircle(centre, 8.5, fill(glass));
      canvas.drawCircle(centre, 3, fill(tyre));
    }
  }

  @override
  bool shouldRepaint(_CarPainter old) =>
      old.body != body ||
      old.shade != shade ||
      old.glass != glass ||
      old.tyre != tyre ||
      old.ground != ground;
}
