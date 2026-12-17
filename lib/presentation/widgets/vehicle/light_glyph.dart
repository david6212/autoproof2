import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/guide/car_guide.dart';

/// A dashboard symbol, drawn. Material has no oil can, check-engine or tyre
/// glyph, and a light nobody can match to their dashboard explains nothing.
class LightGlyphIcon extends StatelessWidget {
  const LightGlyphIcon(this.glyph,
      {super.key, required this.color, this.size = 30});

  final LightGlyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size.square(size),
          painter: _GlyphPainter(glyph, color),
        ),
      );
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color);

  final LightGlyph glyph;
  final Color color;

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color;

  @override
  void paint(Canvas canvas, Size size) {
    // Everything below is drawn on a 24 x 24 grid.
    canvas.scale(size.width / 24, size.height / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;

    void poly(List<double> p, {bool close = false}) {
      final path = Path()..moveTo(p[0], p[1]);
      for (var i = 2; i < p.length; i += 2) {
        path.lineTo(p[i], p[i + 1]);
      }
      if (close) path.close();
      canvas.drawPath(path, line);
    }

    void ring(double x, double y, double r) =>
        canvas.drawCircle(Offset(x, y), r, line);
    void dot(double x, double y, double r) =>
        canvas.drawCircle(Offset(x, y), r, fill);
    void arc(double x, double y, double r, double from, double sweep) =>
        canvas.drawArc(Rect.fromCircle(center: Offset(x, y), radius: r),
            from * math.pi / 180, sweep * math.pi / 180, false, line);

    void wave(double x, double y, double w) {
      final p = Path()..moveTo(x, y);
      for (var i = 0; i < 4; i++) {
        p.relativeQuadraticBezierTo(w / 8, i.isEven ? -2.2 : 2.2, w / 4, 0);
      }
      canvas.drawPath(p, line);
    }

    void bang(double x, double top, double h) {
      canvas.drawLine(Offset(x, top), Offset(x, top + h), line);
      dot(x, top + h + 2.8, 1.1);
    }

    void word(String s, double x, double y, double fontSize) {
      final tp = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            fontFamily: 'Heebo',
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, y - tp.height / 2));
    }

    switch (glyph) {
      case LightGlyph.oil:
        poly([6, 11, 15, 11, 21, 8, 16, 17, 6, 17], close: true);
        poly([6, 12, 2.5, 10, 2.5, 13, 6, 15]);
        poly([10.5, 11, 10.5, 8, 8.5, 8, 12.5, 8]);
        dot(21.3, 13.5, 1.2);
      case LightGlyph.temperature:
        poly([12, 3, 12, 13]);
        poly([12, 4, 15.5, 4]);
        poly([12, 7, 15.5, 7]);
        poly([12, 10, 15.5, 10]);
        dot(12, 14.5, 2.3);
        wave(2, 16.5, 6.5);
        wave(15.5, 16.5, 6.5);
        wave(5, 21, 14);
      case LightGlyph.brake:
        ring(12, 12, 6.8);
        bang(12, 8.3, 4);
        arc(12, 12, 10.2, 125, 110);
        arc(12, 12, 10.2, -55, 110);
      case LightGlyph.battery:
        canvas.drawRect(const Rect.fromLTWH(2.5, 8, 19, 11), line);
        poly([6, 8, 6, 5.5, 9, 5.5, 9, 8]);
        poly([15, 8, 15, 5.5, 18, 5.5, 18, 8]);
        poly([5.5, 13.5, 9.5, 13.5]);
        poly([14.5, 13.5, 18.5, 13.5]);
        poly([16.5, 11.5, 16.5, 15.5]);
      case LightGlyph.steering:
        ring(9.5, 12, 7.5);
        ring(9.5, 12, 2);
        poly([2.5, 10.5, 7.5, 11.5]);
        poly([16.5, 10.5, 11.5, 11.5]);
        poly([9.5, 14, 9.5, 19]);
        bang(21, 7, 6);
      case LightGlyph.evFault:
        poly([2, 16, 2, 11, 5, 10, 7.5, 6, 15, 6, 18, 10, 18, 16], close: true);
        dot(6, 16.5, 2);
        dot(14, 16.5, 2);
        poly([10.8, 7.8, 8.6, 11.2, 11.6, 11.2, 9.4, 14]);
        bang(21.7, 6, 6);
      case LightGlyph.seatbelt:
        dot(12, 4.5, 2.4);
        poly([8, 9, 16, 9, 17.5, 20, 6.5, 20], close: true);
        poly([8.5, 9.5, 16.5, 18]);
      case LightGlyph.door:
        poly([8.5, 4, 15.5, 4, 16.5, 9, 16.5, 20, 7.5, 20, 7.5, 9], close: true);
        poly([7.5, 11, 2.5, 14.5]);
        poly([16.5, 11, 21.5, 14.5]);
      case LightGlyph.engine:
        poly([
          6, 9, 8, 9, 8, 6.5, 6, 6.5, 13, 6.5, 11, 6.5, 11, 9, 14.5, 9, //
          17.5, 11.5, 17.5, 14, 19.5, 14, 19.5, 11, 21.5, 11, 21.5, 19, //
          19.5, 19, 19.5, 17, 17.5, 17, 15.5, 19, 9, 19, 6, 16,
        ], close: true);
        poly([3, 10.5, 3, 16]);
        poly([3, 13.2, 6, 13.2]);
      case LightGlyph.abs:
        ring(12, 12, 7.2);
        arc(12, 12, 10.5, 130, 100);
        arc(12, 12, 10.5, -50, 100);
        word('ABS', 12, 12, 6);
      case LightGlyph.stability:
        poly([5, 11, 7, 6, 17, 6, 19, 11, 19, 14.5, 5, 14.5], close: true);
        poly([5.5, 10.5, 18.5, 10.5]);
        wave(3, 19.5, 7.5);
        wave(13.5, 19.5, 7.5);
      case LightGlyph.tyre:
        final p = Path()
          ..moveTo(6, 4)
          ..cubicTo(2, 8, 2, 14, 6.5, 19)
          ..lineTo(17.5, 19)
          ..cubicTo(22, 14, 22, 8, 18, 4);
        canvas.drawPath(p, line);
        poly([8, 19, 8, 21.3]);
        poly([12, 19, 12, 21.3]);
        poly([16, 19, 16, 21.3]);
        bang(12, 7, 5);
      case LightGlyph.airbag:
        dot(8, 4.5, 2.3);
        poly([8, 9, 8, 16, 14, 16, 17, 21]);
        poly([8, 11.5, 12, 13]);
        ring(16.5, 9.5, 4);
      case LightGlyph.fuel:
        canvas.drawRect(const Rect.fromLTWH(4, 4, 10, 16), line);
        canvas.drawRect(const Rect.fromLTWH(6.5, 6.5, 5, 4), line);
        poly([2.5, 20, 15.5, 20]);
        poly([14, 12, 17, 12, 17, 17, 20, 17, 20, 9, 17, 6]);
      case LightGlyph.particulate:
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(5, 7, 14, 10),
                const Radius.circular(2.5)),
            line);
        poly([1.5, 12, 5, 12]);
        poly([19, 12, 22.5, 12]);
        for (final (x, y) in [
          (8.5, 10.0), (12.0, 10.0), (15.5, 10.0), //
          (8.5, 14.0), (12.0, 14.0), (15.5, 14.0),
        ]) {
          dot(x, y, 1);
        }
      case LightGlyph.adblue:
        word('AdBlue', 12, 7, 6.2);
        canvas.drawPath(
            Path()
              ..moveTo(12, 12)
              ..cubicTo(15.5, 17, 15, 21, 12, 21)
              ..cubicTo(9, 21, 8.5, 17, 12, 12),
            line);
      case LightGlyph.glow:
        poly([1.5, 14, 5, 14]);
        for (final x in [7.0, 12.0, 17.0]) {
          arc(x, 11.5, 2.9, 130, 280);
        }
        poly([19, 14, 22.5, 14]);
      case LightGlyph.lowPower:
        // A tortoise: slow, on purpose.
        arc(11, 15, 7, 180, 180);
        poly([4, 15, 18, 15]);
        poly([6.5, 15, 5.5, 18]);
        poly([15.5, 15, 16.5, 18]);
        poly([8, 9.5, 11, 12.5, 14, 9.5]);
        poly([18, 15, 19.5, 12.5]);
        ring(20.7, 11.3, 1.5);
      case LightGlyph.highBeam:
      case LightGlyph.lowBeam:
      case LightGlyph.fog:
        canvas.drawPath(
            Path()
              ..moveTo(12, 5)
              ..cubicTo(23, 5, 23, 19, 12, 19)
              ..close(),
            line);
        final tilt = glyph == LightGlyph.highBeam ? 0.0 : 2.0;
        for (final y in [6.5, 10.0, 13.5, 17.0]) {
          poly([9, y, 2, y + tilt]);
        }
        if (glyph == LightGlyph.fog) {
          final p = Path()..moveTo(5.5, 4);
          for (var i = 0; i < 4; i++) {
            p.relativeQuadraticBezierTo(i.isEven ? -2.2 : 2.2, 2.1, 0, 4.2);
          }
          canvas.drawPath(p, line);
        }
      case LightGlyph.cruise:
        arc(11, 14, 8, 160, 220);
        poly([11, 14, 15, 9.5]);
        dot(11, 14, 1.4);
        poly([22, 8, 18.5, 11, 22.2, 12.5]);
      case LightGlyph.ready:
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(0.9, 7, 22.2, 10),
                const Radius.circular(2)),
            line);
        word('READY', 12, 12, 6.4);
    }
  }
}
