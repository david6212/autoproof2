import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';

/// The deep green panel a screen opens with: the plate check, a car's name,
/// what the registry answered.
///
/// **At most one per screen.** It is the loudest surface in the app and says
/// "start here"; two of them say nothing.
///
/// Inside it `context.colors` answers with inks that read on green, and a
/// [ElevatedButton] turns white. So a child is written the way it would be
/// anywhere else, and nobody has to remember that muted grey and error red are
/// both unreadable here.
class BrandPanel extends StatelessWidget {
  const BrandPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.xl),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// The palette in force inside the panel. Public so the contrast test
  /// measures the very colours the panel paints.
  static AppPalette inksOn(AppPalette p) => p.copyWith(
        textPrimary: p.onBrand,
        textMuted: const Color(0xFFDCEBE2),
        textSubtle: const Color(0xFFCFE3D7),
        tealText2: const Color(0xFFCFE3D7),
        errorRed: const Color(0xFFFFD0C8),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    final radius = BorderRadius.circular(AppRadius.xxl);

    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [p.tealFill, p.brandDeep],
        ),
        boxShadow: light ? AppShadow.panel : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: CustomPaint(
          painter: _Rings(
            p.onBrand.withValues(alpha: 0.055),
            Directionality.of(context),
          ),
          child: Theme(
            data: theme.copyWith(
              extensions: [inksOn(p)],
              elevatedButtonTheme: ElevatedButtonThemeData(
                // copyWith on the app's own style, not styleFrom merged with
                // it: styleFrom fills every unset field with a property that
                // answers null, which beats the theme's and drops the label
                // to regular weight.
                style: (theme.elevatedButtonTheme.style ?? const ButtonStyle())
                    .copyWith(
                  backgroundColor: WidgetStateProperty.resolveWith((s) =>
                      s.contains(WidgetState.disabled)
                          ? p.onBrand.withValues(alpha: 0.24)
                          : p.onBrand),
                  foregroundColor: WidgetStateProperty.resolveWith((s) =>
                      s.contains(WidgetState.disabled)
                          ? p.onBrand
                          : p.tealFill),
                  elevation: const WidgetStatePropertyAll(0),
                ),
              ),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: p.onBrand),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two wide rings off the far corner. Just enough that the green is a surface
/// rather than a flat fill; faint enough that text crossing them is unaffected.
class _Rings extends CustomPainter {
  const _Rings(this.color, this.direction);

  final Color color;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final x = direction == TextDirection.rtl ? 0.0 : size.width;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 26;
    canvas.drawCircle(Offset(x, 0), 70, paint);
    canvas.drawCircle(Offset(x, 0), 138, paint);
  }

  @override
  bool shouldRepaint(_Rings old) =>
      old.color != color || old.direction != direction;
}
