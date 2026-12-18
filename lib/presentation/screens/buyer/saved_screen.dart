import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_compare.dart';
import '../../../data/models/car_model.dart';
import '../../providers/alert_prefs_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../providers/compare_provider.dart';
import '../../widgets/app_bar_action.dart';
import '../../widgets/app_card.dart';
import '../../widgets/car_card_widget.dart';
import '../../widgets/guest_prompt_view.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/saved_check_icon.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/error_retry.dart';

class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;
    final savedAsync = ref.watch(savedListProvider);
    final savedIds = ref.watch(savedIdsProvider).valueOrNull ?? const {};
    final comparing = ref.watch(compareModeProvider);
    // How much each saved listing has come down since it was saved. Local to
    // this device — noticing a change while the app is shut needs a server.
    final drops = ref.watch(alertEnabledProvider(AlertKind.priceDrops))
        ? ref.watch(priceDropsProvider).valueOrNull ?? const {}
        : const <String, double>{};
    final picked = ref.watch(compareSelectionProvider);

    // Only offer the comparison once there is something to compare.
    // Sold and withdrawn listings cannot be bought, so they are not offered
    // for comparison either.
    final forSale = [
      for (final c in savedAsync.valueOrNull?.cars ?? const <CarModel>[])
        if (c.status == CarStatus.active) c,
    ];
    final canCompare = forSale.length >= 2;

    return Scaffold(
      appBar: AppBar(
        title: Text(comparing ? 'בחרו רכבים להשוואה' : 'רכבים שמורים'),
        actions: [
          if (!isGuest && canCompare)
            AppBarAction(
              icon: comparing ? Icons.close : Icons.compare_arrows,
              label: comparing ? 'ביטול' : 'השוואה',
              onPressed: () {
                final next = !comparing;
                ref.read(compareModeProvider.notifier).state = next;
                // Leaving the mode drops the picks, so returning later starts
                // clean rather than resuming a choice made minutes ago.
                if (!next) {
                  ref.read(compareSelectionProvider.notifier).clear();
                }
              },
            ),
        ],
      ),
      body: SafeArea(
        child: isGuest
            ? GuestPromptView(
                icon: Icons.check_rounded,
                iconWidget:
                    SavedCheckIcon(size: 36, color: context.colors.onBrand),
                title: 'שמרו רכבים שאהבתם',
                body: 'התחברו כדי לשמור רכבים ולחזור אליהם בקלות.',
              )
            : savedAsync.when(
                loading: () =>
                    const CarListSkeleton(padding: EdgeInsets.all(16)),
                error: (_, __) => ErrorRetry(
                  message: 'לא הצלחנו לטעון את השמורים',
                  onRetry: () => ref.invalidate(savedListProvider),
                ),
                data: (list) {
                  final closed = [
                    for (final c in list.cars)
                      if (c.status != CarStatus.active) c,
                  ];
                  if (forSale.isEmpty && closed.isEmpty && list.gone.isEmpty) {
                    return const _EmptySaved();
                  }
                  return CarListView(
                    cars: forSale,
                    padding: EdgeInsets.fromLTRB(
                        16, comparing ? 8 : 16, 16, comparing ? 96 : 16),
                    header: comparing
                        ? Text(
                            'אפשר להשוות עד $maxCompareCars רכבים.',
                            style: context.text.caption,
                          )
                        : forSale.isEmpty
                            ? null
                            : _Summary(
                                count: forSale.length,
                                drops: forSale
                                    .where((c) => (drops[c.id] ?? 0) > 0)
                                    .length,
                              ),
                    trailing: [
                      if (!comparing && (closed.isNotEmpty || list.gone.isNotEmpty))
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          sliver: SliverToBoxAdapter(
                            child: _NoLongerForSale(
                                closed: closed, gone: list.gone),
                          ),
                        ),
                    ],
                    cardBuilder: (car) => CarCard(
                      car: car,
                      saved: savedIds.contains(car.id),
                      priceDrop: drops[car.id],
                      selected: comparing
                          ? picked.any((c) => c.id == car.id)
                          : null,
                      onToggleSave: comparing
                          ? null
                          : () => unsaveWithUndo(context, ref, car),
                      onTap: () {
                        if (!comparing) {
                          context.push('/car/${car.id}');
                          return;
                        }
                        final ok = ref
                            .read(compareSelectionProvider.notifier)
                            .toggle(car);
                        if (!ok) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'אפשר להשוות עד $maxCompareCars רכבים — '
                                    'הסירו אחד כדי להוסיף אחר.'),
                              ),
                            );
                        }
                      },
                    ),
                  );
                },
              ),
      ),
      bottomNavigationBar:
          comparing && !isGuest ? _CompareBar(count: picked.length) : null,
    );
  }
}

/// The bar that appears while picking. It states the count rather than only
/// enabling a button, so "why is this greyed out" never comes up.
class _CompareBar extends ConsumerWidget {
  const _CompareBar({required this.count});

  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = count >= 2;

    return Container(
      padding: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.lg),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.cardBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Text(
                ready
                    ? 'נבחרו $count רכבים'
                    : 'נבחר $count מתוך 2 לפחות',
                style: ready ? AppText.subtitle : context.text.caption,
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: context.colors.tealFill),
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: const Text('השווה'),
              onPressed: ready ? () => context.push('/compare') : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Removes a car from the saved list, with a way back.
///
/// The card vanishes the moment it is unsaved, and the save button sits where
/// a thumb scrolling the list lands. Undo puts back the price remembered at
/// the first save, so a price drop is still measured from where it started.
Future<void> unsaveWithUndo(
    BuildContext context, WidgetRef ref, CarModel car) async {
  final messenger = ScaffoldMessenger.of(context);
  final toggle = ref.read(toggleSavedProvider);
  double? before;
  try {
    before = await ref.read(priceWatchRepositoryProvider).rememberedPrice(car.id);
  } catch (_) {}
  try {
    await toggle(car.id, false);
  } catch (_) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('לא הצלחנו להסיר את הרכב. נסו שוב.')));
    return;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('${car.title} הוסר מהשמורים'),
      action: SnackBarAction(
        label: 'בטלו',
        onPressed: () => toggle(car.id, true, price: before ?? car.price),
      ),
    ));
}

/// The line above the cards: how many, and how many came down in price.
class _Summary extends StatelessWidget {
  const _Summary({required this.count, required this.drops});

  final int count;
  final int drops;

  @override
  Widget build(BuildContext context) {
    final saved = count == 1 ? 'רכב אחד שמור' : '$count רכבים שמורים';
    final fell = drops == 0
        ? ''
        : count == 1
            ? ' · המחיר ירד מאז ששמרתם'
            : drops == 1
                ? ' · באחד מהם המחיר ירד מאז ששמרתם'
                : ' · ב-$drops מהם המחיר ירד מאז ששמרתם';
    return Text('$saved$fell', style: context.text.caption);
  }
}

/// Saved listings that cannot be bought any more.
///
/// They used to sit among the rest as ordinary cards, price and all, so a
/// buyer could set out to see a car that had been sold a week before. And a
/// listing that had expired or been deleted simply dropped out of the list,
/// leaving the buyer to wonder where it went.
class _NoLongerForSale extends ConsumerWidget {
  const _NoLongerForSale({required this.closed, required this.gone});

  final List<CarModel> closed;
  final List<String> gone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsetsDirectional.only(
              start: AppSpace.xs, bottom: AppSpace.sm),
          child: Text('כבר לא למכירה', style: AppText.subtitle),
        ),
        for (final car in closed) ...[
          _ClosedTile(car: car),
          const SizedBox(height: AppSpace.sm),
        ],
        if (gone.isNotEmpty)
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Row(
              children: [
                const IconTile(
                    icon: Icons.link_off, tone: IconTileTone.neutral),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    gone.length == 1
                        ? 'מודעה אחת ששמרתם כבר לא מוצגת: היא פגה או נמחקה.'
                        : '${gone.length} מודעות ששמרתם כבר לא מוצגות: הן פגו או נמחקו.',
                    style: context.text.bodyMuted,
                  ),
                ),
                TextButton(
                  onPressed: () => ref.read(forgetSavedProvider)(gone),
                  child: const Text('הסירו'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ClosedTile extends ConsumerWidget {
  const _ClosedTile({required this.car});

  final CarModel car;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sold = car.status == CarStatus.sold;
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpace.md, AppSpace.sm, AppSpace.xs, AppSpace.sm),
      onTap: () => context.push('/car/${car.id}'),
      child: Row(
        children: [
          IconTile(
            icon: sold ? Icons.sell_outlined : Icons.visibility_off_outlined,
            tone: IconTileTone.neutral,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  car.year > 0 ? '${car.title} · ${car.year}' : car.title,
                  style: AppText.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(sold ? 'הרכב סומן כנמכר' : 'המודעה הוסרה',
                    style: context.text.caption),
              ],
            ),
          ),
          IconButton(
            tooltip: 'הסירו מהשמורים',
            icon: Icon(Icons.close, color: context.colors.textMuted),
            onPressed: () => unsaveWithUndo(context, ref, car),
          ),
        ],
      ),
    );
  }
}

class _EmptySaved extends StatelessWidget {
  const _EmptySaved();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HeroIcon(
              child: SavedCheckIcon(size: 36, color: context.colors.onBrand),
            ),
            const SizedBox(height: AppSpace.lg),
            const Text('עוד אין רכבים שמורים', style: AppText.h3),
            const SizedBox(height: AppSpace.sm),
            Text(
              'לחצו על סימן השמירה בכרטיס של רכב, והוא יחכה לכם כאן. '
              'משניים ומעלה אפשר גם להשוות ביניהם.',
              textAlign: TextAlign.center,
              style: context.text.bodyMuted,
            ),
            const SizedBox(height: AppSpace.xl),
            PrimaryButton(
              label: 'לרכבים למכירה',
              onPressed: () => context.go('/home'),
            ),
          ],
        ),
      ),
    );
  }
}
