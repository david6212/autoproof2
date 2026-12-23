import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_config.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/car_model.dart';
import '../../providers/listing_stats_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/app_card.dart';
import '../../../core/theme/app_dimens.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/icon_tile.dart';

class SellerHomeScreen extends ConsumerWidget {
  const SellerHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).valueOrNull;
    final listingAsync = ref.watch(myActiveListingProvider);
    // No name, no stand-in: "שלום, מוכר" addressed a person by a role.
    final name = user?.name.trim() ?? '';

    return Scaffold(
      appBar: AppBar(title: const Text('מרכז המוכר')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            Text(
              name.isEmpty ? 'שלום' : 'שלום, $name',
              style: AppText.h1.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpace.xs),
            Text('המודעה שלכם ומה שיעזור לה', style: context.text.bodyMuted),
            const SizedBox(height: AppSpace.xl),
            listingAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              // Rendering nothing here made a failed load look like "you
              // have no listing" — the one reading a seller must not be given
              // by accident.
              error:
                  (_, __) => ErrorRetry(
                    compact: true,
                    message: 'לא הצלחנו לטעון את המודעה שלכם',
                    onRetry: () => ref.invalidate(activeCarsProvider),
                  ),
              data:
                  (car) =>
                      car == null
                          ? const _NoListing()
                          : _ActiveListingCard(car: car),
            ),
            const SizedBox(height: AppSpace.xxl),
            Text(
              'טיפים למכירה',
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpace.md),
            // One card of rows rather than a stack of grey boxes.
            //
            // The wording is advice, not statistics: "מודעות עם תמונות נצפות
            // פי 3" was a number nobody measured — the app does not count
            // views — and "כדי לא לאבד קונים" sold the tip on fear.
            const AppCard(
              padding: EdgeInsets.symmetric(vertical: AppSpace.xs),
              child: Column(
                children: [
                  // Advice to do something the app cannot currently do is
                  // worse than no advice: the seller goes looking for the
                  // button.
                  if (AppConfig.storageEnabled)
                    _Tip(
                      icon: Icons.photo_camera_outlined,
                      text:
                          'העלו לפחות 6 תמונות באור יום — מבחוץ, מבפנים ושל מד הקילומטרים.',
                    ),
                  _Tip(
                    icon: Icons.description_outlined,
                    text:
                        'כתבו למה אתם מוכרים ומה טופל לאחרונה — קונים שואלים את זה ראשון.',
                  ),
                  _Tip(
                    icon: Icons.build_outlined,
                    text:
                        'תעדו טיפולים וצרפו קבלות — קונה רואה את התיעוד במודעה.',
                  ),
                  _Tip(
                    icon: Icons.chat_bubble_outline_rounded,
                    text:
                        'ענו להודעות כשאתם יכולים — שאלה שנענתה היא צעד לפגישה.',
                    last: true,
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

class _NoListing extends StatelessWidget {
  const _NoListing();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.xl),
      decoration: BoxDecoration(
        color: context.colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        children: [
          const HeroIcon(icon: Icons.directions_car_rounded, size: 64),
          const SizedBox(height: AppSpace.lg),
          Text(
            'אין לכם מודעה פעילה',
            style: AppText.h3.copyWith(
              fontWeight: FontWeight.w800,
              color: context.colors.tealText,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            'פרסמו את הרכב שלכם ותתחילו לקבל פניות',
            textAlign: TextAlign.center,
            style: AppText.bodySm.copyWith(color: context.colors.tealText2),
          ),
          const SizedBox(height: AppSpace.lg),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.tealFill,
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: () => context.go('/seller/create'),
            icon: const Icon(Icons.add_rounded),
            label: const Text('פרסמו מודעה'),
          ),
        ],
      ),
    );
  }
}

/// "12 צפיות · 3 פניות" under the price. Nothing until both are known.
class _ListingNumbers extends ConsumerWidget {
  const _ListingNumbers({required this.carId});
  final String carId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counting = ref.watch(viewCountingEnabledProvider);
    final views =
        counting ? ref.watch(listingViewsProvider(carId)).valueOrNull : null;
    final people = ref.watch(listingMessagersProvider(carId)).valueOrNull;
    if (people == null || (counting && views == null)) {
      return const SizedBox.shrink();
    }
    final seen = views == 1 ? 'צפייה אחת' : '$views צפיות';
    final wrote = people == 1 ? 'פנייה אחת' : '$people פניות';
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        counting ? '$seen · $wrote' : wrote,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.text.caption,
      ),
    );
  }
}

class _ActiveListingCard extends StatelessWidget {
  const _ActiveListingCard({required this.car});
  final CarModel car;

  @override
  Widget build(BuildContext context) {
    // AppCard's own onTap, so the ripple is clipped to the card. The InkWell
    // that wrapped it before painted its splash UNDER the card's fill.
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => context.go('/seller/listing'),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SizedBox(
              width: 88,
              height: 88,
              child:
                  car.coverPhoto == null
                      ? Container(
                        color: context.colors.tealLight,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.directions_car_rounded,
                          size: 34,
                          color: context.colors.tealText2,
                        ),
                      )
                      : CachedNetworkImage(
                        imageUrl: car.coverPhoto!,
                        fit: BoxFit.cover,
                      ),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: context.colors.tealFill,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpace.xs + 2),
                    Flexible(
                      child: Text(
                        'המודעה הפעילה שלכם',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.caption.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  car.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.title.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  MoneyFormatter.format(car.price),
                  textDirection: TextDirection.ltr,
                  style: AppText.title.copyWith(
                    fontWeight: FontWeight.w800,
                    color: context.colors.tealText2,
                  ),
                ),
                _ListingNumbers(carId: car.id),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.colors.textSubtle),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.text, this.last = false});
  final IconData icon;
  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: [
              IconTile(icon: icon, size: 36),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(text, style: AppText.bodySm.copyWith(height: 1.4)),
              ),
            ],
          ),
        ),
        if (!last) Divider(height: 1, color: context.colors.cardBorder),
      ],
    );
  }
}
