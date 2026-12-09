import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';

/// The app's standard surface: white, [AppRadius.xl] corners, lifted by a soft
/// shadow in light mode and outlined in dark mode (see [build]).
///
/// This exact decoration was hand-written 24 times across 20 files before this
/// widget existed. Use it for any panel; pass [elevated] for floating overlays.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.margin,
    this.color,
    this.radius = AppRadius.xl,
    this.bordered = true,
    this.borderColor,
    this.borderWidth = 1,
    this.elevated = false,
    this.onTap,
    this.onLongPress,
    this.clipBehavior = Clip.none,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  /// Defaults to the theme's surface. Nullable rather than defaulted in the
  /// constructor because the default now depends on the active theme, and a
  /// default value must be a compile-time constant.
  final Color? color;

  final double radius;
  final bool bordered;

  /// Overrides the hairline border — for a card that is selected or otherwise
  /// singled out. Defaults to the theme's neutral card border.
  final Color? borderColor;

  final double borderWidth;

  final bool elevated;
  final VoidCallback? onTap;

  /// A press-and-hold action on the whole card — the chat list uses it to
  /// offer removing a conversation, the way a phone's own lists do.
  final VoidCallback? onLongPress;

  /// Set to [Clip.antiAlias] when children paint to the card's edge (a tinted
  /// header row, an image) so they follow the rounded corners.
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    // 12/2026 redesign. On the light page a plain card no longer draws a grey
    // outline: a soft two-layer shadow lifts it instead, which is what made
    // the app read as current rather than as a form. A border the CALLER
    // asked for (a warning, a correction) is a signal and is always drawn.
    // Dark mode keeps the outline: a shadow on a near-black page is invisible,
    // and the card would dissolve into it.
    final light = Theme.of(context).brightness == Brightness.light;
    final signal = borderColor != null;
    final outline = bordered && (signal || !light);
    final soft = bordered && light && !signal && !elevated && color == null;

    final decorated = Container(
      padding: padding,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: color ?? context.colors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: outline
            ? Border.all(
                color: borderColor ?? context.colors.cardBorder,
                width: borderWidth,
              )
            : (bordered && light && !signal && color != null)
                // A tinted card has no shadow to separate it, so it keeps a
                // hairline in its own tint family.
                ? Border.all(color: context.colors.cardBorder, width: borderWidth)
                : null,
        boxShadow: soft
            ? const [
                BoxShadow(
                  color: Color(0x0A10241A),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
                BoxShadow(
                  color: Color(0x1410241A),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ]
            : elevated
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: child,
    );

    return Container(
      margin: margin,
      child: onTap == null && onLongPress == null
          ? decorated
          : InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              borderRadius: BorderRadius.circular(radius),
              child: decorated,
            ),
    );
  }
}

/// Where a panel's content comes from. Shown as a badge so official records and
/// user-generated content can never be mistaken for one another
/// (BUSINESS_ROADMAP 9.3).
enum DataSource {
  /// Ministry of Transport records via data.gov.il.
  official,

  /// Reports, notes and ratings submitted by users.
  community,

  /// Invented, for a demonstration listing. Not a source at all, which is the
  /// point: this badge exists so a panel can never show figures without saying
  /// where they came from, and "we made them up" is an answer it has to be
  /// able to give.
  demo,
}

/// An [AppCard] with the app's standard section header: a teal icon, a bold
/// title, an optional trailing badge, and an explanatory line underneath.
///
/// The car page's panels (official data, notes, encounters, journey, plate
/// history) all repeated this header by hand.
class AppSectionCard extends StatelessWidget {
  const AppSectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.margin,
    this.source,
  });

  final IconData icon;
  final String title;
  final Widget child;

  /// Labels the panel official or community. Omit for panels that present no
  /// factual claims (e.g. the buyer's own journey checklist).
  final DataSource? source;

  /// Short line under the title explaining what the panel is for.
  final String? subtitle;

  /// Badge or action shown at the end of the title row.
  final Widget? trailing;

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: context.colors.teal),
              const SizedBox(width: AppSpace.sm - 2),
              Expanded(child: Text(title, style: AppText.subtitle)),
              if (trailing != null) trailing!,
            ],
          ),
          if (source != null) ...[
            const SizedBox(height: AppSpace.sm - 2),
            DataSourceBadge(source: source!),
          ],
          if (subtitle != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(subtitle!, style: context.text.caption),
          ],
          const SizedBox(height: AppSpace.md),
          child,
        ],
      ),
    );
  }
}

/// States whether a panel holds official records or user-submitted content.
class DataSourceBadge extends StatelessWidget {
  const DataSourceBadge({super.key, required this.source});

  final DataSource source;

  @override
  Widget build(BuildContext context) {
    // Blue = official record, orange = community report. Two different hues
    // (not two shades of the brand green) so the distinction survives a glance.
    final (bg, fg, icon, label) = switch (source) {
      DataSource.official => (
          context.colors.agentBlueBg,
          context.colors.agentBlue,
          Icons.account_balance,
          'מידע רשמי · משרד התחבורה',
        ),
      DataSource.community => (
          context.colors.dealerOrangeBg,
          context.colors.dealerOrange,
          Icons.groups_outlined,
          'מידע קהילתי · דיווחי משתמשים',
        ),
      DataSource.demo => (
          context.colors.warnBg,
          context.colors.warnText,
          Icons.science_outlined,
          'נתוני הדגמה · לא ממשרד התחבורה',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: source == DataSource.community
            ? Border.all(color: context.colors.cardBorder)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          // Flexible, because this badge now also appears inside a narrow
          // comparison column. Everywhere it has room it is unchanged — a
          // `min` row only gives a Flexible child the space it asked for.
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.bold, color: fg)),
          ),
        ],
      ),
    );
  }
}

/// The app-wide liability notice. Show it at the foot of any screen that mixes
/// official records with user reports (BUSINESS_ROADMAP 9.11).
class LiabilityNotice extends StatelessWidget {
  const LiabilityNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: context.colors.background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.gavel_outlined, size: 15, color: context.colors.textSubtle),
          const SizedBox(width: AppSpace.sm - 2),
          Expanded(
            child: Text(AppStrings.liabilityNotice, style: context.text.micro),
          ),
        ],
      ),
    );
  }
}

/// Small rounded count badge used next to section titles.
class AppCountBadge extends StatelessWidget {
  const AppCountBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: context.colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.xs + 2),
      ),
      child: Text('$count',
          style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: context.colors.tealText)),
    );
  }
}
