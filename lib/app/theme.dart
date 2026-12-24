import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import '../core/theme/app_dimens.dart';
import '../core/theme/app_palette.dart';

/// BonnetCheck app theme — Heebo font, teal brand palette, clean fintech feel.
///
/// Both themes are built from the same recipe; only the [AppPalette] differs.
/// Writing them separately is how a dark theme drifts out of step with the
/// light one.
class AppTheme {
  AppTheme._();

  static ThemeData get light => _build(Brightness.light, AppPalette.light);

  static ThemeData get dark => _build(Brightness.dark, AppPalette.dark);

  static ThemeData _build(Brightness brightness, AppPalette p) {
    // The family is bundled with the app; naming it on the base theme makes
    // it the default for every style that does not set one, which is most of
    // them.
    final base = ThemeData(
      brightness: brightness,
      useMaterial3: true,
      fontFamily: 'Heebo',
    );

    return base.copyWith(
      // Widgets read their colours from here via `context.colors`.
      extensions: [p],
      scaffoldBackgroundColor: p.background,
      colorScheme: base.colorScheme.copyWith(
        primary: p.teal,
        secondary: p.mintAccent,
        surface: p.surface,
        error: p.errorRed,
        // Without this, Material's own surfaces (dialogs, list tiles, menus)
        // keep their default ink and go unreadable on the dark palette.
        onSurface: p.textPrimary,
      ),
      textTheme: base.textTheme.apply(
        fontFamily: 'Heebo',
        bodyColor: p.textPrimary,
        displayColor: p.textPrimary,
      ),
      // The app bar is no longer a green band. It was the loudest thing on
      // every screen and it competed with the content; on the page colour with
      // a hairline under it, the screen's own material is what you see first.
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.textPrimary,
        elevation: 0,
        // Material 3 tints the bar when content scrolls beneath it. That would
        // put the colour shift straight back, halfway down every scroll.
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        // 12/2026 redesign: a heavy title on the reading edge, the way current
        // Israeli apps name a page. A light centred title was the single thing
        // that made every screen read like a settings page.
        centerTitle: false,
        titleSpacing: AppSpace.lg,
        titleTextStyle: TextStyle(
          fontFamily: 'Heebo',
          fontSize: 21,
          fontWeight: FontWeight.w800,
          height: 1.2,
          color: p.textPrimary,
        ),
        // What separates the bar from the page now that they share a colour.
        shape: Border(bottom: BorderSide(color: p.cardBorder)),
        // Icons in the OS status bar have to invert with the bar underneath
        // them, or they vanish. Flutter infers this from the background, but
        // inferring it is exactly what stops being true the next time somebody
        // overrides a single screen's bar.
        systemOverlayStyle: brightness == Brightness.light
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.tealFill,
          foregroundColor: p.onBrand,
          minimumSize: const Size.fromHeight(54),
          // A low green lift on the light page; the one thing to press should
          // sit above the page, not be printed on it. Flat in the dark, where
          // a shadow is invisible, and Material drops it when disabled.
          elevation: brightness == Brightness.light ? 3 : 0,
          shadowColor: p.brandDeep.withValues(alpha: 0.55),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Heebo',
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      // Filled/outlined buttons were styled inline at ~24 call sites; these
      // defaults mean a plain FilledButton/OutlinedButton already looks right.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.tealFill,
          foregroundColor: p.onBrand,
          // Height only — `Size.fromHeight` would set an INFINITE minimum
          // width and stretch every button, including dialog actions.
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Heebo',
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          // Label is green ink on the page, so it takes the ink token (6.74:1
          // light / 8.09:1 dark). The border stays [teal] — an outline is a
          // graphic, and 3:1 is its floor.
          foregroundColor: p.tealText2,
          side: BorderSide(color: p.teal, width: 1.5),
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Heebo',
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: p.cardBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg, vertical: AppSpace.lg),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: p.cardBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: p.cardBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: p.teal, width: 2),
        ),
      ),

      // Material's default switch is a lavender-grey thumb in an outlined
      // track — the most dated-looking control on every settings screen. On:
      // the fill green with a white thumb. Off: a plain grey track.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStatePropertyAll(p.onBrand),
        // Off is textSubtle at half strength, not cardBorder: a white thumb
        // on a hairline-grey track all but disappeared on a white card.
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? p.tealFill
                : p.textSubtle.withValues(alpha: 0.5)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),

      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: p.cardBorder),
        backgroundColor: p.surface,
        selectedColor: p.tealFill,
        checkmarkColor: p.onBrand,
        labelStyle: TextStyle(
          fontFamily: 'Heebo',
          fontWeight: FontWeight.w600,
          // A selected chip is filled, so dark text on it would not read.
          color: WidgetStateColor.resolveWith((states) =>
              states.contains(WidgetState.selected)
                  ? p.onBrand
                  : p.textPrimary),
        ),
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: WidgetStatePropertyAll(BorderSide(color: p.cardBorder)),
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? p.tealFill : p.surface),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? p.onBrand : p.textPrimary),
          textStyle: const WidgetStatePropertyAll(TextStyle(
              fontFamily: 'Heebo', fontSize: 15, fontWeight: FontWeight.w600)),
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xxl),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'Heebo',
          fontSize: 19,
          fontWeight: FontWeight.w800,
          color: p.textPrimary,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
        ),
      ),

      // Floating and rounded, in the page's ink: a message that sits above
      // the content rather than a grey strip welded to the bottom edge.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.textPrimary,
        contentTextStyle: TextStyle(
          fontFamily: 'Heebo',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: p.background,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.tealFill,
        foregroundColor: p.onBrand,
        elevation: 2,
        extendedTextStyle: const TextStyle(
          fontFamily: 'Heebo',
          fontSize: 15,
          fontWeight: FontWeight.w800,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
        ),
      ),

      dividerTheme: DividerThemeData(color: p.cardBorder, space: 1),

      // Tabs as a heavy label over a short rounded bar, not Material's thin
      // full-width underline with a grey rule under the whole row.
      tabBarTheme: TabBarThemeData(
        labelColor: p.textPrimary,
        unselectedLabelColor: p.textMuted,
        labelStyle: const TextStyle(
            fontFamily: 'Heebo', fontSize: 15, fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(
            fontFamily: 'Heebo', fontSize: 15, fontWeight: FontWeight.w600),
        indicatorSize: TabBarIndicatorSize.label,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: p.tealFill, width: 3),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
        dividerColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}
