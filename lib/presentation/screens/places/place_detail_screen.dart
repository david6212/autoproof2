import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/place.dart';
import '../../../data/models/place_review.dart';
import '../../../data/models/service_record.dart';
import '../../providers/auth_provider.dart';
import '../../providers/operator_inbox_provider.dart';
import '../../providers/place_provider.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/navigate_sheet.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/skeleton.dart';
import '../../../app/router.dart' show popOrHome;
import '../../widgets/garage/star_rating.dart';
import '../../widgets/login_required_sheet.dart';

/// A garage or a car wash: what it is, what people said, and what you did here.
///
/// **Two rules hold this page together.**
///
/// The badge at the top says where the entry came from, always. A place
/// somebody typed in and a place on an official register are not the same
/// claim, and a reader has no way to tell them apart from the name.
///
/// And the average is withheld below three reviews. Two people rendered as
/// "5.0" reads as a verdict on a business that has no idea it is being scored.
class PlaceDetailScreen extends ConsumerWidget {
  const PlaceDetailScreen({super.key, required this.placeId});

  final String placeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placeAsync = ref.watch(placeByIdProvider(placeId));

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('פרטי המקום'),
      ),
      body: SafeArea(
        child: placeAsync.when(
          loading: () => const FlowLoading(),
          error:
              (_, __) => ErrorRetry(
                message: 'לא הצלחנו לטעון את המקום',
                onRetry: () => ref.invalidate(placeByIdProvider(placeId)),
              ),
          data:
              (place) => place == null ? const _Missing() : _Body(place: place),
        ),
      ),
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing();

  @override
  Widget build(BuildContext context) => const FlowMessage(
    icon: Icons.storefront_outlined,
    title: 'המקום הזה כבר לא ברשימה',
    body: 'ייתכן שהוסר לאחר שכמה אנשים דיווחו שאינו קיים.',
  );
}

class _Body extends ConsumerWidget {
  const _Body({required this.place});

  final Place place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviewsAsync = ref.watch(placeReviewsProvider(place.id));

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.md,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      children: [
        _Header(place: place),
        const SizedBox(height: AppSpace.md),
        _Actions(place: place),
        const SizedBox(height: AppSpace.xl),
        _UsedHere(place: place),
        reviewsAsync.when(
          loading:
              () => const Skeleton(
                width: double.infinity,
                height: 110,
                radius: AppRadius.xl,
              ),
          error:
              (_, __) => ErrorRetry(
                compact: true,
                message: 'לא הצלחנו לטעון את הביקורות',
                onRetry: () => ref.invalidate(placeReviewsProvider(place.id)),
              ),
          data:
              (reviews) => _Reviews(
                place: place,
                reviews: reviews,
                myUid: ref.watch(authStateProvider).valueOrNull?.uid,
              ),
        ),
        const SizedBox(height: AppSpace.md),
        const _Disclaimer(),
        _ReportRow(place: place),
      ],
    );
  }
}

/// Opens the review form, or says why it cannot.
void _openReview(BuildContext context, WidgetRef ref, String placeId) {
  if (ref.read(authStateProvider).valueOrNull == null) {
    showLoginRequired(context, action: 'לכתוב ביקורת');
    return;
  }
  context.push('/place/$placeId/review');
}

class _Header extends StatelessWidget {
  const _Header({required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final address = [
      place.address,
      place.city,
    ].map((s) => s.trim()).where((s) => s.isNotEmpty).join(', ');
    final phone = (place.phone ?? '').trim();

    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: colors.headerTint,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(
                icon:
                    place.category.id == 'car_wash'
                        ? Icons.local_car_wash_outlined
                        : Icons.build_outlined,
                size: 48,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      style: AppText.h1.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(place.category.label, style: context.text.bodyMuted),
                  ],
                ),
              ),
            ],
          ),
          // Below three reviews there is no average here at all; the reviews
          // section says how many there are and when a number will appear.
          if (place.hasEnoughRatings) ...[
            const SizedBox(height: AppSpace.md),
            Wrap(
              spacing: AppSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(place.ratingAvg.toStringAsFixed(1), style: AppText.h2),
                StarRating(rating: place.ratingAvg, size: 18),
                Text(
                  'לפי ${place.ratingCount} ביקורות',
                  style: context.text.bodyMuted,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.md),
          if (address.isNotEmpty)
            _Detail(icon: Icons.place_outlined, text: address),
          // The number is written out, not only behind the button: a computer
          // has no dialler, and a number that can be read can still be dialled.
          _Detail(
            icon: Icons.call_outlined,
            text: phone.isEmpty ? 'לא נרשם מספר טלפון' : phone,
            isNumber: phone.isNotEmpty,
          ),
          const SizedBox(height: AppSpace.xs),
          // Where the entry came from. Never optional: a community entry and
          // an official one are different claims, and the name alone does
          // not tell them apart.
          _Chip(
            text:
                place.isCommunity ? 'נוסף על ידי הקהילה' : 'רשום במשרד התחבורה',
            fg: place.isCommunity ? colors.dealerOrange : colors.agentBlue,
            bg: place.isCommunity ? colors.dealerOrangeBg : colors.agentBlueBg,
          ),
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.icon,
    required this.text,
    this.isNumber = false,
  });

  final IconData icon;
  final String text;

  /// A phone number reads left to right even on a Hebrew page.
  final bool isNumber;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: context.colors.textMuted),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child:
              isNumber
                  ? SelectableText(
                    text,
                    textDirection: TextDirection.ltr,
                    textAlign:
                        Directionality.of(context) == TextDirection.rtl
                            ? TextAlign.right
                            : TextAlign.left,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                  )
                  : Text(text, style: AppText.body),
        ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.fg, required this.bg});

  final String text;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: fg),
    ),
  );
}

class _Actions extends StatelessWidget {
  const _Actions({required this.place});

  final Place place;

  Future<void> _open(Uri uri) async {
    // Silent on failure: there is no useful thing to say when a phone has no
    // dialler or no map, and an error toast about it helps nobody.
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final phone = (place.phone ?? '').trim();
    final query = [
      place.name,
      place.address,
      place.city,
    ].map((p) => p.trim()).where((p) => p.isNotEmpty).join(' ');

    // Offered even without coordinates, which is most community entries:
    // `addCommunityPlace` stores 0,0 because the add screen does not capture a
    // location. NavigateSheet sends the name and the town instead, which is
    // what a person would have typed anyway — and it refuses to hand 0,0 to a
    // navigation app, which would confidently drive somebody into the Atlantic.
    void navigate() => NavigateSheet.show(
      context,
      lat: place.lat,
      lng: place.lng,
      query: query,
      label: place.name,
    );
    final byName =
        !NavigateSheet.destinationFor(
          lat: place.lat,
          lng: place.lng,
          query: query,
        ).isCoords;

    const navigateIcon = Icon(Icons.navigation_outlined, size: 18);
    final call = FilledButton.icon(
      icon: const Icon(Icons.call_outlined, size: 18),
      label: const Text('התקשרו'),
      onPressed: () => _open(Uri(scheme: 'tel', path: phone)),
    );
    final drive = OutlinedButton.icon(
      icon: navigateIcon,
      label: const Text('נווטו'),
      onPressed: navigate,
    );
    // Two labels do not fit side by side on a narrow phone with large text.
    final largeText = MediaQuery.textScalerOf(context).scale(10) > 13;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One filled button, and it is the call when there is a number: a
        // garage is rung before it is driven to. Without one, the only thing
        // left to do is go there.
        if (phone.isEmpty)
          FilledButton.icon(
            icon: navigateIcon,
            label: const Text('נווטו'),
            onPressed: navigate,
          )
        else ...[
          if (largeText) ...[
            call,
            const SizedBox(height: AppSpace.sm),
            drive,
          ] else
            Row(
              children: [
                Expanded(flex: 3, child: call),
                const SizedBox(width: AppSpace.sm),
                Expanded(flex: 2, child: drive),
              ],
            ),
        ],
        if (byName) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            place.address.trim().isEmpty
                ? 'לא נרשמה כתובת מדויקת, אז הניווט יחפש לפי השם והעיר. '
                    'כדאי לוודא את היעד לפני שיוצאים.'
                : 'הניווט יחפש לפי השם והכתובת. '
                    'כדאי לוודא את היעד לפני שיוצאים.',
            style: context.text.caption,
          ),
        ],
      ],
    );
  }
}

/// "This place does not exist."
///
/// Only offered for community entries — there is nothing useful a reader can
/// tell us about an official register, and a report button on one would invite
/// people to use it as a complaint box about the business.
///
/// **Three reports hide the place, and the third reporter's device is what
/// hides it**, because this plan has no server to do it. The count is shown
/// before the tap and the report cannot be withdrawn, so nobody files one
/// casually.
class _ReportRow extends ConsumerWidget {
  const _ReportRow({required this.place});

  final Place place;

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    if (ref.read(authStateProvider).valueOrNull == null) {
      showLoginRequired(context, action: 'לדווח על מקום');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('המקום הזה לא קיים?'),
            content: const Text(
              'אחרי שלושה דיווחים המקום יפסיק להופיע ברשימות. '
              'אי אפשר לבטל דיווח.',
              style: AppText.body,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('ביטול'),
              ),
              TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('דווחו'),
              ),
            ],
          ),
    );
    if (ok != true || !context.mounted) return;

    // A failure used to escape from here unhandled: no message, and the
    // reader left believing the report had been filed.
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reportPlaceProvider)(place.id);
      messenger.showSnackBar(
        const SnackBar(content: Text('תודה. הדיווח נרשם.')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('לא הצלחנו לשלוח את הדיווח. נסו שוב.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!place.isCommunity) return const SizedBox.shrink();
    final state = ref.watch(placeReportStateProvider(place.id)).valueOrNull;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpace.md,
        children: [
          if (state != null && state.count > 0)
            Text(
              state.count == 1
                  ? 'אדם אחד דיווח שהמקום הזה לא קיים'
                  : '${state.count} אנשים דיווחו שהמקום הזה לא קיים',
              style: context.text.micro,
            ),
          if (state?.mine == true)
            Text('דיווחת', style: context.text.micro)
          else
            TextButton.icon(
              icon: const Icon(Icons.flag_outlined, size: 16),
              label: const Text('המקום לא קיים'),
              style: TextButton.styleFrom(
                foregroundColor: context.colors.textMuted,
              ),
              onPressed: () => _report(context, ref),
            ),
        ],
      ),
    );
  }
}

/// "You have been here three times" — visible to the owner of the passport and
/// to nobody else.
///
/// It is built from the reader's own service records, so it cannot leak: there
/// is no query here that could return somebody else's visits.
class _UsedHere extends ConsumerWidget {
  const _UsedHere({required this.place});

  final Place place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicles = ref.watch(myVehiclesProvider).valueOrNull ?? const [];
    if (vehicles.isEmpty) return const SizedBox.shrink();

    final records = <ServiceRecord>[];
    for (final v in vehicles) {
      final services = ref.watch(vehicleServicesProvider(v.id)).valueOrNull;
      if (services == null) continue;
      records.addAll(services.where((s) => s.placeId == place.id));
    }
    // An entry that was corrected later is the same visit written twice.
    final replaced = {for (final r in records) r.correctsServiceId};
    records.removeWhere((r) => replaced.contains(r.id));
    if (records.isEmpty) return const SizedBox.shrink();

    records.sort((a, b) => b.date.compareTo(a.date));
    final paid = records.fold<int>(0, (sum, r) => sum + r.cost);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xl),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const IconTile(icon: Icons.directions_car_outlined, size: 36),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        records.length == 1
                            ? 'הייתם כאן פעם אחת'
                            : 'הייתם כאן ${records.length} פעמים',
                        style: AppText.title,
                      ),
                      Text(
                        'מתוך הטיפולים שרשמתם. רק אתם רואים את זה.',
                        style: context.text.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            for (final r in records.take(_shown)) ...[
              const SizedBox(height: AppSpace.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.title, style: AppText.body),
                        Text(
                          DateFormatter.format(r.date),
                          style: context.text.caption,
                        ),
                      ],
                    ),
                  ),
                  if (r.cost > 0) ...[
                    const SizedBox(width: AppSpace.sm),
                    Text(
                      MoneyFormatter.format(r.cost),
                      style: AppText.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ],
            if (records.length > 1 && paid > 0) ...[
              const SizedBox(height: AppSpace.md),
              Divider(height: 1, color: context.colors.cardBorder),
              const SizedBox(height: AppSpace.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'סך הכול שרשמתם כאן',
                      style: context.text.bodyMuted,
                    ),
                  ),
                  Text(MoneyFormatter.format(paid), style: AppText.title),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The latest few. The rest are in the car's own service log.
  static const _shown = 3;
}

class _Reviews extends ConsumerWidget {
  const _Reviews({
    required this.place,
    required this.reviews,
    required this.myUid,
  });

  final Place place;
  final List<PlaceReview> reviews;
  final String? myUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The reader's own review first, always. Everything else newest first.
    final mine = reviews.where((r) => r.uid == myUid).toList();
    final others = reviews.where((r) => r.uid != myUid).toList();
    // The operator is sent hidden reviews as well; they count for nobody.
    final counted = reviews.where((r) => !r.hiddenByOperator).toList();

    // Their review can exist without being in the list, once it was hidden.
    final wroteOne =
        mine.isNotEmpty ||
        ref.watch(myPlaceReviewProvider(place.id)).valueOrNull != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text('ביקורות', style: AppText.h3),
            if (counted.isNotEmpty) ...[
              const SizedBox(width: AppSpace.sm),
              AppCountBadge(count: counted.length),
            ],
          ],
        ),
        const SizedBox(height: AppSpace.md),
        if (reviews.isEmpty) ...[
          AppCard(
            child: Row(
              children: [
                const IconTile(icon: Icons.rate_review_outlined, size: 36),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'אין עדיין ביקורות על המקום הזה.',
                        style: AppText.subtitle,
                      ),
                      if (!wroteOne) ...[
                        const SizedBox(height: 2),
                        Text(
                          'הייתם כאן? היו הראשונים לדרג.',
                          style: context.text.bodySmMuted,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ] else if (place.hasEnoughRatings &&
            counted.length >= Place.minRatingsToShow) ...[
          _Breakdown(reviews: counted),
          const SizedBox(height: AppSpace.md),
        ] else if (!place.hasEnoughRatings) ...[
          Text(
            'נציג ממוצע מ-${Place.minRatingsToShow} ביקורות ומעלה.',
            style: context.text.bodySmMuted,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        // Once theirs is in the list, editing it sits on the review itself.
        if (mine.isEmpty) ...[
          OutlinedButton.icon(
            icon: Icon(
              wroteOne ? Icons.edit_outlined : Icons.star_outline_rounded,
              size: 18,
            ),
            label: Text(wroteOne ? 'ערכו את הביקורת שלכם' : 'כתבו ביקורת'),
            onPressed: () => _openReview(context, ref, place.id),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        for (final r in mine)
          _ReviewTile(placeId: place.id, review: r, isMine: true),
        for (final r in others)
          _ReviewTile(placeId: place.id, review: r, isMine: false),
      ],
    );
  }
}

/// How the ratings are spread, five stars down to one.
///
/// An average alone hides the difference between "everybody said four" and
/// "half said five and half said two". Shown only where the average is.
class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.reviews});

  final List<PlaceReview> reviews;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      child: Column(
        children: [
          for (var stars = 5; stars >= 1; stars--)
            _row(
              context,
              colors,
              stars,
              reviews.where((r) => r.rating == stars).length,
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, AppPalette colors, int stars, int count) {
    final width = MediaQuery.textScalerOf(context).scale(18);
    return Semantics(
      container: true,
      label:
          count == 1
              ? 'ביקורת אחת בדירוג $stars מתוך 5'
              : '$count ביקורות בדירוג $stars מתוך 5',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox(
              width: width,
              child: Text('$stars', style: context.text.captionBold),
            ),
            Icon(Icons.star_rounded, size: 15, color: colors.warnText),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value: count / reviews.length,
                  minHeight: 8,
                  color: colors.warnText,
                  backgroundColor: colors.background,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            SizedBox(
              width: width * 1.4,
              child: Text(
                '$count',
                textAlign: TextAlign.end,
                style: context.text.caption,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewTile extends ConsumerWidget {
  const _ReviewTile({
    required this.placeId,
    required this.review,
    required this.isMine,
  });

  final String placeId;
  final PlaceReview review;
  final bool isMine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final isOperator = ref.watch(isOperatorProvider);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: AppCard(
        borderColor: isMine ? colors.teal : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Only the operator is ever sent a hidden review, so this marker is
            // only ever seen by the one person who can restore it.
            if (review.hiddenByOperator) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: colors.warnBg,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  'מוסתרת — לא מוצגת לאף אחד',
                  style: context.text.micro.copyWith(color: colors.warnText),
                ),
              ),
              const SizedBox(height: AppSpace.sm),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    isMine ? 'הביקורת שלכם' : review.displayName,
                    style: AppText.subtitle,
                  ),
                ),
                Text(
                  DateFormatter.format(review.createdAt),
                  style: context.text.micro,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.xs),
            StarRating(rating: review.rating.toDouble()),
            if (review.text.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              Text(review.text, style: AppText.bodySm),
            ],
            if (review.serviceType.isNotEmpty ||
                review.vehicleModel.isNotEmpty ||
                review.costPaid != null) ...[
              const SizedBox(height: AppSpace.sm),
              Wrap(
                spacing: AppSpace.xs + 2,
                runSpacing: AppSpace.xs,
                children: [
                  for (final tag in [
                    if (review.serviceType.isNotEmpty) review.serviceType,
                    if (review.vehicleModel.isNotEmpty) review.vehicleModel,
                    if (review.costPaid != null)
                      MoneyFormatter.format(review.costPaid!),
                  ])
                    _Chip(
                      text: tag,
                      fg: colors.textMuted,
                      bg: colors.background,
                    ),
                ],
              ),
            ],
            if (review.wasEdited) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                'עודכנה ב-${DateFormatter.format(review.editedAt!)}',
                style: context.text.micro,
              ),
            ],
            if (isMine)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('ערכו את הביקורת'),
                  onPressed: () => _openReview(context, ref, placeId),
                ),
              ),
            if (!isMine || isOperator)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child:
                    isOperator
                        ? TextButton(
                          onPressed: () => _toggleHidden(ref),
                          style: _quiet(colors),
                          child: Text(
                            review.hiddenByOperator ? 'החזר לתצוגה' : 'הסתר',
                            style: const TextStyle(fontSize: 12),
                          ),
                        )
                        : TextButton(
                          onPressed: () => _report(context, ref),
                          style: _quiet(colors),
                          child: const Text(
                            'דווחו על הביקורת',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
              ),
          ],
        ),
      ),
    );
  }

  ButtonStyle _quiet(AppPalette colors) => TextButton.styleFrom(
    foregroundColor: colors.textSubtle,
    visualDensity: VisualDensity.compact,
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
  );

  Future<void> _toggleHidden(WidgetRef ref) {
    final repo = ref.read(placeRepositoryProvider);
    return review.hiddenByOperator
        ? repo.restoreReview(placeId: placeId, reviewUid: review.uid)
        : repo.hideReview(placeId: placeId, reviewUid: review.uid);
  }

  /// The route for somebody who thinks a review is false or defamatory.
  ///
  /// Before this there was none. The only report on the screen was "this place
  /// does not exist", so a garage owner who found a review calling them
  /// thieves had no way to say so inside the app — and a platform's exposure
  /// in defamation tends to grow once it has been told and has not acted. A
  /// report lands in the operator's inbox under the same fourteen days the
  /// published documents promise.
  Future<void> _report(BuildContext context, WidgetRef ref) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      showLoginRequired(context, action: 'לדווח על ביקורת');
      return;
    }
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('לדווח על הביקורת?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'נבדוק את הדיווח ונחזור אליכם תוך 14 יום. '
                  'ביקורת שנמצאת פוגענית או שקרית מוסתרת — היא לא נמחקת.',
                  style: AppText.bodySm,
                ),
                const SizedBox(height: AppSpace.md),
                TextField(
                  controller: reason,
                  maxLength: 300,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'מה לא בסדר בה? (לא חובה)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('ביטול'),
              ),
              TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('דווחו'),
              ),
            ],
          ),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final filed = await ref
          .read(placeRepositoryProvider)
          .reportReview(
            placeId: placeId,
            reviewUid: review.uid,
            reporterUid: uid,
            reason: reason.text,
          );
      messenger.showSnackBar(
        SnackBar(
          // A second report is said to be a second report, not pretended to be
          // a new one.
          content: Text(
            filed
                ? 'הדיווח התקבל. נחזור אליכם תוך 14 יום.'
                : 'כבר דיווחתם על הביקורת הזאת.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('לא הצלחנו לשלוח את הדיווח. נסו שוב.')),
      );
    }
  }
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpace.md),
    decoration: BoxDecoration(
      color: context.colors.background,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      border: Border.all(color: context.colors.cardBorder),
    ),
    child: Text(
      'הדירוגים נכתבו על ידי משתמשים ומשקפים את חווייתם האישית. '
      'BonnetCheck אינה בודקת מוסכים ואינה ממליצה עליהם.',
      style: context.text.micro,
    ),
  );
}
