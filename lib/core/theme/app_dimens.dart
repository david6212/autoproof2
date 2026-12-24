import 'package:flutter/painting.dart';

/// Shape and spacing scale. Before this existed the app used 14 different
/// corner radii and ad-hoc padding; pick the nearest step here instead of
/// inventing a new number.
class AppRadius {
  AppRadius._();

  /// Chips, small tags, inline badges.
  static const xs = 8.0;

  /// Inner elements: note tiles, banners, small buttons.
  static const sm = 12.0;

  /// Inputs and primary buttons.
  static const md = 14.0;

  /// Cards, sheets, panels — the default container radius.
  static const lg = 16.0;

  /// Bottom sheets and large surfaces.
  static const xl = 20.0;

  /// Dialogs and bottom sheets — the largest surfaces, the softest corner.
  static const xxl = 28.0;

  /// Fully rounded pills and avatars.
  static const pill = 999.0;
}

/// Spacing scale — multiples of 4, so vertical rhythm stays consistent.
class AppSpace {
  AppSpace._();

  static const xxs = 2.0;
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// The lift under a surface on the light page. Dark mode draws an outline
/// instead: a shadow on near-black is invisible.
class AppShadow {
  AppShadow._();

  /// Cards, tiles, rows. Close and wide, so the edge is crisp and the lift is
  /// soft.
  static const card = [
    BoxShadow(color: Color(0x0D10241A), blurRadius: 3, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x1210241A), blurRadius: 24, offset: Offset(0, 8)),
  ];

  /// The deep green panel. Tinted with its own green.
  static const panel = [
    BoxShadow(color: Color(0x3D12442B), blurRadius: 26, offset: Offset(0, 12)),
  ];
}
