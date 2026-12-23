import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/car_model.dart';
import '../../providers/cars_provider.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/registry_refresh_card.dart';
import '../../widgets/app_card.dart';
import '../../widgets/share_listing_button.dart';
import '../../../core/theme/app_dimens.dart';
import '../../widgets/error_retry.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/icon_tile.dart';
import '../../providers/listing_stats_provider.dart';
import '../../widgets/listing_fields.dart';

class MyListingScreen extends ConsumerWidget {
  const MyListingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listingAsync = ref.watch(myActiveListingProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('המודעה שלי')),
      body: SafeArea(
        child: listingAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error:
              (_, __) => ErrorRetry(
                message: 'לא הצלחנו לטעון את המודעה',
                onRetry: () => ref.invalidate(activeCarsProvider),
              ),
          data: (car) => car == null ? const _Empty() : _Content(car: car),
        ),
      ),
    );
  }
}

class _Content extends ConsumerWidget {
  const _Content({required this.car});
  final CarModel car;

  int get _daysActive => DateTime.now().difference(car.createdAt).inDays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Null until the number arrives, and shown as a dash: a zero that turns
    // into a twelve was a false statement for a second.
    final counting = ref.watch(viewCountingEnabledProvider);
    final views =
        counting ? ref.watch(listingViewsProvider(car.id)).valueOrNull : null;
    final messagers = ref.watch(listingMessagersProvider(car.id)).valueOrNull;
    final wrote = _Stat(
      icon: Icons.chat_bubble_outline_rounded,
      label: 'שלחו הודעה',
      value: messagers == null ? '—' : '$messagers',
    );

    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        // Up here only while buyers have no registry date to read. Once there
        // is one, the refresh is upkeep and waits at the bottom.
        if (car.govCheckedAt == null) RegistryRefreshCard(car: car),
        if (!car.handStated) _StateHandCard(car: car),
        AppCard(
          padding: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                // A placeholder does not need the room a photo does.
                height: car.coverPhoto == null ? 120 : 180,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    car.coverPhoto == null
                        ? Container(
                          color: context.colors.tealLight,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.directions_car_rounded,
                            size: 56,
                            color: context.colors.tealText2,
                          ),
                        )
                        : CachedNetworkImage(
                          imageUrl: car.coverPhoto!,
                          fit: BoxFit.cover,
                        ),
                    PositionedDirectional(
                      top: AppSpace.md,
                      start: AppSpace.md,
                      child: _LivePill(days: _daysActive),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      car.title,
                      style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      MoneyFormatter.format(car.price),
                      textDirection: TextDirection.ltr,
                      style: AppText.h2.copyWith(
                        fontWeight: FontWeight.w800,
                        color: context.colors.tealText2,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      [
                        '${car.year}',
                        car.handLabel,
                        '${NumberFormat('#,###', 'en').format(car.km)} ק"מ',
                        if (car.area.isNotEmpty) car.area,
                      ].join(' · '),
                      style: context.text.bodySmMuted,
                    ),
                    const SizedBox(height: AppSpace.md),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('ערכו מחיר ופרטים'),
                      onPressed: () => context.push('/seller/listing/edit'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        if (counting) ...[
          Row(
            children: [
              _Stat(
                icon: Icons.visibility_outlined,
                label: 'צפו במודעה',
                value: views == null ? '—' : '$views',
              ),
              wrote,
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xs,
              AppSpace.md,
              AppSpace.xs,
              AppSpace.md,
            ),
            child: Text(
              [
                'כל חשבון נספר פעם אחת, אם אישר מדידת שימוש. מי שגולש בלי '
                    'להתחבר לא נספר, כך שייתכן שצפו יותר.',
                if (car.createdAt.isBefore(viewCountingSince))
                  'צפיות נספרות מ-${DateFormat('dd/MM/yyyy').format(viewCountingSince)}.',
              ].join(' '),
              style: context.text.caption,
            ),
          ),
        ],
        Row(
          children: [
            if (!counting) wrote,
            _Stat(
              icon: Icons.build_outlined,
              label: 'טיפולים מתועדים',
              value: '${car.serviceCount}',
            ),
          ],
        ),
        const SizedBox(height: AppSpace.xl),
        // The seller is the one with a reason to spread their own listing,
        // so this gets a full-width button rather than an icon.
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.tealFill,
            minimumSize: const Size.fromHeight(52),
          ),
          icon: const Icon(Icons.ios_share),
          label: const Text('שתפו את המודעה'),
          onPressed: () => shareListing(context, car),
        ),
        const SizedBox(height: AppSpace.md),
        AppCard(
          padding: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _ActionRow(
                icon: Icons.visibility_outlined,
                label: 'צפו בעמוד המודעה',
                onTap: () => context.push('/car/${car.id}'),
              ),
              Divider(height: 1, color: context.colors.cardBorder),
              _ActionRow(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'הצ\'אטים שלי',
                onTap: () => context.go('/chats'),
              ),
              Divider(height: 1, color: context.colors.cardBorder),
              // The seller's own way in to the history. Reachable from the
              // listing rather than only from the garage, because somebody
              // who published the ordinary way has no reason to look in the
              // garage at all.
              _DocumentServicesButton(car: car),
            ],
          ),
        ),
        if (car.serviceCount == 0) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            'מודעה עם היסטוריית טיפולים מתועדת אומרת לקונה משהו שהתיאור לא '
            'יכול לומר.',
            style: context.text.caption,
          ),
        ],
        const SizedBox(height: AppSpace.xl),
        if (car.govCheckedAt != null) RegistryRefreshCard(car: car),
        _SellerActions(carId: car.id),
      ],
    );
  }
}

/// "Live · N days", on the photo. A fact about the listing, in the place a
/// seller looks first.
class _LivePill extends StatelessWidget {
  const _LivePill({required this.days});
  final int days;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: context.colors.tealFill,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: context.colors.onBrand,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: AppSpace.xs + 2),
          Text(
            days == 0
                ? 'פעילה · עלתה היום'
                : days == 1
                ? 'פעילה · יום אחד'
                : 'פעילה · $days ימים',
            style: TextStyle(
              color: context.colors.onBrand,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of the actions card: tile, label, chevron.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.md,
        ),
        child: Row(
          children: [
            IconTile(icon: icon, size: 36),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(
                label,
                style: AppText.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            busy
                ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : Icon(
                  Icons.chevron_right_rounded,
                  color: context.colors.textSubtle,
                ),
          ],
        ),
      ),
    );
  }
}

/// Lets the seller mark the listing as sold or remove it. Both actions ask for
/// confirmation first, then flip the car's status (which drops it from the
/// active marketplace feed).
class _SellerActions extends ConsumerWidget {
  const _SellerActions({required this.carId});
  final String carId;

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmLabel,
    required Color confirmColor,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('ביטול'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: confirmColor),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(confirmLabel),
              ),
            ],
          ),
    );
    return ok ?? false;
  }

  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    CarStatus status,
    String snackText,
  ) async {
    // Held before the write: the live list drops the car the moment it is
    // closed, and this widget goes with it.
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.maybeOf(context);
    try {
      await ref.read(updateListingStatusProvider).call(carId, status);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'לא הצלחנו לעדכן, והמודעה עדיין פעילה. בדקו את החיבור ונסו שוב.',
          ),
        ),
      );
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(snackText)));
    router?.go('/seller');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Outlined, not filled: "share" above is the everyday action; this
        // happens once, and two solid green bars competed for the eye.
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: context.colors.tealText2,
            side: BorderSide(color: context.colors.tealFill, width: 1.5),
            minimumSize: const Size.fromHeight(52),
          ),
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('סמנו כנמכר'),
          onPressed: () async {
            final ok = await _confirm(
              context,
              title: 'לסמן כנמכר?',
              body:
                  'המודעה תוסר מרשימת הרכבים הפעילים. אפשר לפרסם רכב חדש לאחר מכן.',
              confirmLabel: 'כן, נמכר',
              // The FILL token. `teal` is the identity green and carries white
              // at only 3.96:1 — under the floor for a button label, which is
              // the whole reason the two are separate tokens.
              confirmColor: context.colors.tealFill,
            );
            if (ok && context.mounted) {
              await _apply(
                context,
                ref,
                CarStatus.sold,
                'מזל טוב! המודעה סומנה כנמכרה',
              );
            }
          },
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: context.colors.errorRed),
          icon: const Icon(Icons.delete_outline),
          label: const Text('הסירו מודעה'),
          onPressed: () async {
            final ok = await _confirm(
              context,
              title: 'להסיר את המודעה?',
              body:
                  'הקונים לא יראו אותה יותר ברשימה. כדי להחזיר אותה תצטרכו '
                  'לפרסם מחדש.',
              confirmLabel: 'הסירו',
              confirmColor: context.colors.errorRed,
            );
            if (ok && context.mounted) {
              await _apply(context, ref, CarStatus.removed, 'המודעה הוסרה');
            }
          },
        ),
      ],
    );
  }
}

/// Listings published before the app asked show "יד לא צוינה" to buyers.
/// The seller is the only one who knows, so the question goes to them.
class _StateHandCard extends ConsumerStatefulWidget {
  const _StateHandCard({required this.car});
  final CarModel car;

  @override
  ConsumerState<_StateHandCard> createState() => _StateHandCardState();
}

class _StateHandCardState extends ConsumerState<_StateHandCard> {
  int? _hand;
  bool _busy = false;

  Future<void> _save() async {
    final hand = _hand;
    if (hand == null) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(carRepositoryProvider).setHand(widget.car.id, hand);
      ref.invalidate(
        carByIdProvider(widget.car.id),
      ); // the live list updates itself
      messenger.showSnackBar(
        const SnackBar(content: Text('היד עודכנה במודעה')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('לא הצלחנו לעדכן. נסו שוב.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.people_outline, size: 36),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('כמה ידיים היו לרכב?', style: AppText.subtitle),
                    Text(
                      'קונים רואים כרגע "יד לא צוינה", והמודעה לא מופיעה '
                      'בחיפוש לפי יד.',
                      style: context.text.bodySmMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          HandField(value: _hand, onChanged: (v) => setState(() => _hand = v)),
          const SizedBox(height: AppSpace.md),
          FilledButton(
            onPressed: _hand == null || _busy ? null : _save,
            child: Text(_busy ? 'שומרים…' : 'עדכנו במודעה'),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: AppCard(
        margin: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
        padding: const EdgeInsets.symmetric(
          vertical: AppSpace.md,
          horizontal: AppSpace.xs,
        ),
        child: Column(
          children: [
            IconTile(icon: icon, size: 30),
            const SizedBox(height: AppSpace.sm),
            Text(
              value,
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.micro,
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const HeroIcon(icon: Icons.directions_car_rounded),
            const SizedBox(height: AppSpace.lg),
            Text(
              'אין לכם מודעה פעילה',
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'אחרי הפרסום תוכלו לערוך כאן את המחיר, לראות כמה פנו אליכם '
              'ולסמן שהרכב נמכר.',
              textAlign: TextAlign.center,
              style: context.text.bodySmMuted,
            ),
            const SizedBox(height: AppSpace.lg),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.tealFill,
              ),
              onPressed: () => context.go('/seller/create'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('פרסמו מודעה'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens — creating it first if need be — the passport behind this listing.
///
/// A seller who published the ordinary way has no passport, so the first tap
/// makes one for this plate and attaches it. The second tap onward just opens
/// it. Either way they land on the services tab of a real, append-only
/// history rather than a free-text box that would carry no weight with a buyer.
class _DocumentServicesButton extends ConsumerStatefulWidget {
  const _DocumentServicesButton({required this.car});

  final CarModel car;

  @override
  ConsumerState<_DocumentServicesButton> createState() =>
      _DocumentServicesButtonState();
}

class _DocumentServicesButtonState
    extends ConsumerState<_DocumentServicesButton> {
  bool _working = false;

  Future<void> _open() async {
    setState(() => _working = true);
    String? vehicleId;
    try {
      vehicleId = await ref.read(documentListingProvider)(widget.car);
    } catch (_) {
      // Same message as "none": either way there is nothing to open, and the
      // spinner must not turn forever.
    }
    if (!mounted) return;
    setState(() => _working = false);
    if (vehicleId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('לא הצלחנו לפתוח את תיק הרכב')),
      );
      return;
    }
    context.push('/vehicle/$vehicleId');
  }

  @override
  Widget build(BuildContext context) {
    final documented = widget.car.serviceCount > 0;

    // The nudge under it moved up to [_Content], below the actions card.
    return _ActionRow(
      icon: Icons.build_outlined,
      label:
          documented
              ? 'תיק הטיפולים (${widget.car.serviceCount})'
              : 'תעדו את הטיפולים שעשיתם',
      busy: _working,
      onTap: _working ? null : _open,
    );
  }
}
