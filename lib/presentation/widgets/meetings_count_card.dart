import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/date_formatter.dart';
import '../../data/models/car_model.dart';
import '../providers/meeting_provider.dart';
import 'app_card.dart';
import 'icon_tile.dart';

/// How many people set a meeting to see this car.
///
/// It says a meeting was SET, because that is what both people confirmed;
/// whether they came, and why they did not buy, nobody checked. The reader is
/// given the number and how long the car has been up, and draws the
/// conclusion. Nothing while the number is zero: a car nobody came to see yet
/// is not a finding.
class MeetingsCountCard extends ConsumerWidget {
  const MeetingsCountCard({super.key, required this.car, this.now});

  final CarModel car;

  /// Fixed in tests.
  final DateTime? now;

  static String headline(int n) => n == 1
      ? 'אדם אחד קבע לראות את הרכב'
      : '$n אנשים קבעו לראות את הרכב';

  static String standing(DateTime posted, {DateTime? now}) {
    final days = -DateFormatter.daysUntil(posted, now: now);
    if (days <= 0) return 'הרכב פורסם היום ועדיין למכירה.';
    return days == 1
        ? 'הרכב פורסם אתמול ועדיין למכירה.'
        : 'הרכב מפורסם $days ימים ועדיין למכירה.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (car.isDemo || car.status != CarStatus.active) {
      return const SizedBox.shrink();
    }
    final n = ref.watch(carMeetingsCountProvider(car.id)).valueOrNull ?? 0;
    if (n <= 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: AppCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconTile(icon: Icons.event_available_rounded, size: 40),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(headline(n),
                      style: AppText.subtitle
                          .copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(standing(car.createdAt, now: now),
                      style: AppText.bodySm),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    'נספרות פגישות ששני הצדדים אישרו בצ\'אט. פגישה שבוטלה '
                    'לא נספרת.',
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
