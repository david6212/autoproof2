import 'package:flutter/material.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../core/utils/date_formatter.dart';

/// One line of tinted status about a car.
class StatusStrip extends StatelessWidget {
  const StatusStrip({
    super.key,
    required this.icon,
    required this.text,
    required this.foreground,
    required this.background,
    this.detail,
  });

  final IconData icon;
  final String text;
  final String? detail;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: AppText.bodySm.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (detail != null)
                  Text(detail!,
                      style: AppText.bodySm.copyWith(color: foreground)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything that is close on one car, or the next date when nothing is.
///
/// The garage card and the car's own page both draw this, so they cannot
/// disagree. Every close item is listed: showing the first alone hid a
/// service that was due behind an insurance renewal.
class DueStrips extends StatelessWidget {
  const DueStrips({super.key, required this.dues, this.openRecalls = 0});

  /// Most pressing first, as `CarDue.all` gives them.
  final List<CarDue> dues;
  final int openRecalls;

  static bool hasAny(List<CarDue> dues, int openRecalls) =>
      openRecalls > 0 || dues.any((d) => d.isDueSoon || _nextText(d) != null);

  static String? _nextText(CarDue d) {
    if (d.date != null) return '${d.title} · ${DateFormatter.format(d.date!)}';
    if (d.kmLeft != null) return '${d.title} · ${d.when}';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final close = dues.where((d) => d.isDueSoon).toList();
    final next = openRecalls > 0 || close.isNotEmpty
        ? null
        : dues.map(_nextText).nonNulls.firstOrNull;

    final strips = [
      if (openRecalls > 0)
        StatusStrip(
          icon: Icons.campaign_outlined,
          text: openRecalls == 1
              ? 'קריאת שירות פתוחה'
              : '$openRecalls קריאות שירות פתוחות',
          detail: 'התיקון מבוצע ללא תשלום בסוכנות מורשית.',
          foreground: c.errorRed,
          background: c.errorBg,
        ),
      for (final d in close)
        StatusStrip(
          icon: d.isOverdue ? Icons.error_outline : Icons.schedule,
          text: '${d.title} · ${d.when}',
          foreground: d.isOverdue ? c.errorRed : c.warnText,
          background: d.isOverdue ? c.errorBg : c.warnBg,
        ),
      if (next != null)
        StatusStrip(
          icon: Icons.event_outlined,
          text: 'הבא בתור: $next',
          foreground: c.textMuted,
          background: c.background,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in strips.indexed) ...[
          if (i > 0) const SizedBox(height: AppSpace.sm),
          s,
        ],
      ],
    );
  }
}
