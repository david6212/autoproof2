import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import 'icon_tile.dart';
import 'map_cluster.dart';
import 'skeleton.dart';

/// The pieces the two map screens (fuel stations, inspection centres) share.
///
/// Each screen used to carry its own bubble, dot, search field and empty
/// state, and they had drifted: one search field had a clear button and the
/// other did not, one explained a missing location and the other only greyed
/// a chip out.

/// The search at the top of the sheet. The controller belongs to the screen:
/// this field scrolls out of the list and is rebuilt, and without one it came
/// back blank while the list was still filtered by what it used to say.
class MapSearchField extends StatelessWidget {
  const MapSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    OutlineInputBorder line(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: color, width: width),
        );
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search, size: 22),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'נקו חיפוש',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        filled: true,
        fillColor: c.surface,
        border: line(c.cardBorder),
        enabledBorder: line(c.cardBorder),
        focusedBorder: line(c.teal, 1.6),
      ),
    );
  }
}

/// A filter or sort pill. Disabled rather than hidden when it cannot apply,
/// so the option is discoverable before there is data behind it.
class MapChip extends StatelessWidget {
  const MapChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final IconData? icon;

  /// Null disables the chip.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = selected && onTap != null;
    final fg = onTap == null
        ? c.textSubtle
        : on
            ? c.onBrand
            : c.textMuted;
    final shape = BorderRadius.circular(AppRadius.pill);
    return Semantics(
      button: true,
      selected: on,
      enabled: onTap != null,
      child: Material(
        // tealFill, not teal: white on teal is 3.96:1.
        color: on ? c.tealFill : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(color: on ? c.tealFill : c.cardBorder),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Text(label,
                      style: AppText.bodySm
                          .copyWith(fontWeight: FontWeight.w600, color: fg)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How far away, on the trailing edge of a card.
class DistancePill extends StatelessWidget {
  const DistancePill({super.key, required this.meters});
  final double meters;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: context.colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        fmtDistance(meters),
        style:
            context.text.captionBold.copyWith(color: context.colors.tealText),
      ),
    );
  }
}

/// One place on the map: a ringed green disc, so it reads against any tile.
class MapPin extends StatelessWidget {
  const MapPin({super.key, required this.icon, this.selected = false});

  final IconData icon;

  /// The place whose card is open — inverted and larger, so it is findable by
  /// shape and size and not by hue alone.
  final bool selected;

  /// The marker box, which is also the tap target.
  static const box = 48.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = selected ? 44.0 : 34.0;
    return Center(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: selected ? c.surface : c.tealFill,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.tealText2 : c.onBrand,
            width: selected ? 3.5 : 2,
          ),
          boxShadow: _lift,
        ),
        child: Icon(icon,
            size: size * 0.5, color: selected ? c.tealText2 : c.onBrand),
      ),
    );
  }
}

const _lift = [
  BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2)),
];

/// Several nearby places collapsed into one counted bubble. Tapping it zooms
/// in until the group breaks apart. Labelled with the town when the whole
/// cluster sits in one.
class ClusterBubble extends StatelessWidget {
  const ClusterBubble({super.key, required this.cluster});
  final MapCluster cluster;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final count = cluster.count;
    // 46 is the ceiling the clustering radii were measured against.
    final size = count >= 10
        ? 46.0
        : count >= 5
            ? 41.0
            : 36.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.tealFill,
            shape: BoxShape.circle,
            border: Border.all(color: c.onBrand, width: 2.5),
            boxShadow: _lift,
          ),
          child: Text('$count',
              style: AppText.bodySm
                  .copyWith(color: c.onBrand, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: c.surface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(AppRadius.xs),
          ),
          child: Text(
            cluster.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.text.tiny
                .copyWith(fontWeight: FontWeight.bold, color: c.tealText),
          ),
        ),
      ],
    );
  }
}

/// The blue "you are here" dot.
class MeDot extends StatelessWidget {
  const MeDot({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.agentBlue,
        shape: BoxShape.circle,
        border: Border.all(color: c.onBrand, width: 3),
        boxShadow: [
          BoxShadow(
              color: c.agentBlue.withValues(alpha: 0.4),
              blurRadius: 8,
              spreadRadius: 2),
        ],
      ),
    );
  }
}

/// Why nothing is sorted by distance. Goes straight into a [Stack].
///
/// Places itself below the glass title bar AND the map credit. It used to sit
/// 8px from the top of a map that runs under the title bar, so it was drawn
/// behind the title and nobody could read it.
class LocationHint extends StatelessWidget {
  const LocationHint({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 38,
      left: 12,
      right: 12,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.warnBg,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.location_off, size: 16, color: c.warnText),
              const SizedBox(width: 6),
              Flexible(
                child: Text(text,
                    style: context.text.caption.copyWith(color: c.warnText)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Placeholder rows while the register loads, clear of the glass title bar.
class MapLoading extends StatelessWidget {
  const MapLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(AppSpace.lg,
          AppSpace.lg + MediaQuery.paddingOf(context).top, AppSpace.lg, 0),
      itemCount: 5,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpace.md),
      itemBuilder: (_, __) => const Skeleton(height: 132, radius: AppRadius.xl),
    );
  }
}

/// Nothing found, or nothing loaded — always with the way out of it.
class MapMessage extends StatelessWidget {
  const MapMessage({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HeroIcon(icon: icon, size: 64),
            const SizedBox(height: AppSpace.lg),
            Text(text,
                textAlign: TextAlign.center, style: context.text.bodyMuted),
            if (actionLabel != null) ...[
              const SizedBox(height: AppSpace.md),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
