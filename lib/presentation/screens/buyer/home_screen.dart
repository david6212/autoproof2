import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/plate_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/car_model.dart';
import '../../providers/analytics_provider.dart';
import '../../providers/alert_prefs_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../providers/chat_provider.dart';
import '../../widgets/publish_fab.dart';
import '../../widgets/app_card.dart';
import '../../widgets/car_card_widget.dart';
import '../../widgets/fact_chip.dart';
import '../../widgets/login_required_sheet.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/search_filter_sheet.dart';
import '../../widgets/saved_check_icon.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/glass.dart';
import '../../widgets/plate_field.dart';
import '../../widgets/primary_button_widget.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const _filters = [
    'הכל',
    'משפחתי',
    'קרוסאובר',
    'היברידי',
    'חשמלי',
    'ספורט',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final carsAsync = ref.watch(filteredCarsProvider);
    final filters = ref.watch(carFiltersProvider);
    final query = ref.watch(carSearchProvider);
    final savedIds = ref.watch(savedIdsProvider).valueOrNull ?? const {};
    final filtering = !filters.isDefault || query.trim().isNotEmpty;

    void toggleType(String f) {
      final types = {...filters.types};
      if (f == 'הכל') {
        types.clear();
      } else if (types.contains(f)) {
        types.remove(f);
      } else if (types.length < 4) {
        types.add(f);
      }
      ref.read(carFiltersProvider.notifier).state =
          filters.copyWith(types: types);
    }

    // Everything above the cards, in every state of the list: the plate check
    // first, then the listings' own heading, search and type filters. They
    // scroll away together — the plate check is the reason most people open
    // the app, and the listings are what they find below it.
    List<Widget> leading(int? count) => [
          const SliverToBoxAdapter(child: _PlateHero()),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(
                    title: 'מודעות למכירה',
                    actionLabel: count == null
                        ? null
                        : count == 1
                            ? 'מודעה אחת'
                            : '$count מודעות',
                    onAction: null,
                  ),
                  const SizedBox(height: AppSpace.md),
                  const _SearchCard(),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: _FilterPills(
                filters: _filters,
                selectedTypes: filters.types,
                onToggle: toggleType,
              ),
            ),
          ),
        ];

    return Scaffold(
      // Lifted by hand: under a shell that extends its body behind the nav
      // bar, a nested Scaffold places its button at the very bottom — behind
      // the glass, where nobody can see or press it.
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: navClearance(context)),
        child: const PublishFab(),
      ),
      // Not the bottom: the listings run on under the shell's glass bar, and
      // the list pads itself clear of it.
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(),
            Expanded(
              child: carsAsync.when(
                loading: () => _Scroll(
                  leading: leading(null),
                  child: const _LoadingCards(),
                ),
                error: (e, _) => _Scroll(
                  leading: leading(null),
                  fill: true,
                  child: _ErrorState(
                    onRetry: () => ref.invalidate(activeCarsProvider),
                  ),
                ),
                data: (cars) => cars.isEmpty
                    ? _Scroll(
                        leading: leading(0),
                        fill: true,
                        child: _EmptyState(
                          filtering: filtering,
                          onClear: () {
                            ref.read(carFiltersProvider.notifier).state =
                                const CarFilters();
                            ref.read(carSearchProvider.notifier).state = '';
                          },
                        ),
                      )
                    : _CarList(
                        cars: cars,
                        savedIds: savedIds,
                        leading: leading(cars.length),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top of Home: the mark and the utility actions. Fixed; everything below
/// it scrolls.
///
/// This used to be a solid teal band carrying a slogan in large white bold.
/// It was the loudest thing on the screen and it competed with the listings,
/// which are the reason anyone opens the app. It now sits on the page colour
/// and lets the brand mark do the identifying.
///
/// The mark is deliberately small — 26px of emblem against an 18px wordmark.
/// A home screen does not have to announce which app it is; the person opening
/// it already knows.
class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      // A faint wash, now that the app bar is no longer a green band. It gives
      // the top of Home an edge without shouting, and the search pill sitting
      // on it reads as a control rather than dissolving into the page.
      color: context.colors.headerTint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BrandLogo(size: 26),
              const SizedBox(width: AppSpace.sm),
              const BrandWordmark(fontSize: 18),
              const Spacer(),
              // Saved gave up its bottom tab to the garage. It earns a place
              // here instead: it is the one thing a buyer returns to mid-search,
              // and the comparison lives inside it — so burying saved buried
              // the comparison with it, two screens deep and unguessable.
              _HeaderButton(
                icon: Icons.check_rounded,
                iconWidget: SavedCheckIcon(size: 19, color: context.colors.textMuted),
                tooltip: 'רכבים שמורים',
                onTap: () => context.push('/saved'),
              ),
              const SizedBox(width: AppSpace.sm),
              _HeaderButton(
                icon: Icons.info_outline,
                tooltip: 'אודות BonnetCheck',
                onTap: () => context.push('/about'),
              ),
              const SizedBox(width: AppSpace.sm),
              const _NotificationBell(),
            ],
          ),
        ],
      ),
    );
  }
}

/// The plate check — the first thing on Home, and the reason it exists.
///
/// **The listings are what this app hopes to have; the registry is what it
/// has.** Until 12/2026 this was a one-line row above the feed. It is the one
/// capability that works for every car on the road, for somebody with no
/// account, looking at a car on another site or standing next to it in a car
/// park — so it leads, and the listings follow below.
///
/// The number is typed here and asked on [CheckPlateScreen], handed over in
/// the route's `extra` rather than the address, which on the web is browser
/// history: the screen promises the number is kept nowhere.
class _PlateHero extends ConsumerStatefulWidget {
  const _PlateHero();

  @override
  ConsumerState<_PlateHero> createState() => _PlateHeroState();
}

class _PlateHeroState extends ConsumerState<_PlateHero> {
  final _plate = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _plate.dispose();
    super.dispose();
  }

  void _check() {
    final digits = PlateFormatter.digitsOnly(_plate.text);
    final error = Validators.plate(digits);
    setState(() => _error = error);
    if (error != null) return;
    FocusScope.of(context).unfocus();
    context.push('/check', extra: digits);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.colors.headerTint,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('ראיתם רכב? בדקו מה רשום עליו', style: AppText.h1),
          const SizedBox(height: AppSpace.xs),
          Text(
            'שנת ייצור, בעלות, הטסט האחרון והקילומטראז\' שנרשם בו, כשהוא במאגר — ממאגרי '
            'משרד התחבורה. גם לרכב שראיתם באתר אחר או ברחוב.',
            style: context.text.bodySmMuted,
          ),
          const SizedBox(height: AppSpace.lg),
          PlateField(
            controller: _plate,
            errorText: _error,
            onSubmitted: (_) => _check(),
          ),
          const SizedBox(height: AppSpace.md),
          PrimaryButton(label: 'בדקו את הרכב', onPressed: _check),
          const SizedBox(height: AppSpace.md),
          // What the reader is not asked for, said where they decide.
          const Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpace.lg,
            runSpacing: AppSpace.xs,
            children: [
              _Assurance(icon: Icons.person_off_outlined, text: 'בלי חשבון'),
              _Assurance(
                  icon: Icons.visibility_off_outlined,
                  text: 'המספר לא נשמר'),
              _Assurance(
                  icon: Icons.account_balance_outlined,
                  text: 'מקור: data.gov.il'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Assurance extends StatelessWidget {
  const _Assurance({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: context.colors.tealText2),
        const SizedBox(width: 4),
        Text(text, style: context.text.micro),
      ],
    );
  }
}

/// One scrolling page for the states with no cards — loading, nothing found,
/// an error — so the plate check stays on top whatever the listings are doing.
/// A registry lookup does not need the feed to have loaded.
class _Scroll extends StatelessWidget {
  const _Scroll({required this.leading, required this.child, this.fill = false});

  final List<Widget> leading;
  final Widget child;

  /// Centre [child] in whatever height is left, rather than stacking it.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final bottom = EdgeInsets.only(bottom: navClearance(context));
    return CustomScrollView(
      slivers: [
        ...leading,
        if (fill)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: bottom + const EdgeInsets.symmetric(vertical: 24),
              child: child,
            ),
          )
        else
          SliverPadding(
            padding: bottom,
            sliver: SliverToBoxAdapter(child: child),
          ),
      ],
    );
  }
}

class _LoadingCards extends StatelessWidget {
  const _LoadingCards();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          children: [
            CarCardSkeleton(),
            SizedBox(height: 14),
            CarCardSkeleton(),
          ],
        ),
      ),
    );
  }
}

/// A utility action in the header: a white rounded square on the tint, rather
/// than a bare glyph. On a tinted band a plain icon reads as decoration; a
/// surface behind it says it can be pressed.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconWidget,
  });

  final IconData icon;

  /// Drawn instead of [icon] when the mark is not a Material glyph — the saved
  /// mark is the brand check, painted in code.
  final Widget? iconWidget;

  final String tooltip;
  final VoidCallback onTap;

  static const size = 38.0;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: context.colors.cardBorder),
            ),
            // Centred, not a bare child: a fixed-size Container hands its
            // child TIGHT constraints, so the painted check (which asks for
            // 19px) was stretched to the full 40 and read as a giant tick
            // beside two normal icons.
            child: Center(
              child: iconWidget ??
                  Icon(icon, size: 19, color: context.colors.textMuted),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bell with a count of genuinely unread messages. No badge when there are
/// none — the count comes from chat documents, never from a placeholder.
class _NotificationBell extends ConsumerWidget {
  const _NotificationBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(alertEnabledProvider(AlertKind.chatReplies))
        ? ref.watch(unreadCountProvider)
        : 0;

    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        _HeaderButton(
          icon: Icons.notifications_none,
          tooltip: 'התראות',
          onTap: () => context.push('/notifications'),
        ),
        if (count > 0)
          // Pinned to the button's own corner. It used to sit inside an
          // IconButton's 48px touch area, which is bigger than the visible
          // square — so the dot floated away from the bell it belongs to.
          Positioned(
            top: -4,
            right: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              constraints: const BoxConstraints(minWidth: 16),
              decoration: BoxDecoration(
                color: context.colors.errorRed,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                count > 9 ? '9+' : '$count',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.colors.onBrand,
                    fontSize: 10,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ),
      ],
    );
  }
}

/// The white panel on the tinted header: what the screen is for, the live
/// search field, and shortcuts into the three filters people actually reach
/// for.
///
/// **The reference design's version is a form** — area, price, years and a
/// "חיפוש" button that produces results. This one keeps the app's live
/// filtering: the list below is already the answer and updates as you type, so
/// a submit button would be a control that does nothing.
///
/// The reference also carries a "רק רכבים עם נתונים רשמיים" toggle. That is
/// dropped rather than drawn: every listing here is created from a plate
/// lookup, so the switch would be a no-op — and worse, offering it implies
/// some listings have no official data behind them.
class _SearchCard extends ConsumerWidget {
  const _SearchCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = _activeFilters(ref.watch(carFiltersProvider));

    void openFilters() => showSearchFilterSheet(
          context,
          ref.read(activeCarsProvider).valueOrNull ?? const [],
        );

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md + 2),
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('חיפוש רכב', style: AppText.subtitle),
              const SizedBox(width: AppSpace.xs + 2),
              Icon(Icons.auto_awesome, size: 14, color: context.colors.teal),
            ],
          ),
          const SizedBox(height: AppSpace.xxs),
          Text('מצאו את הרכב הבא שלכם, ללא הפתעות',
              style: context.text.micro),
          const SizedBox(height: AppSpace.md),
          const _SearchField(),
          // The row is a SUMMARY of an active search, not a set of controls —
          // so it only exists once there is something to summarise. Three
          // empty buttons that all opened the same sheet were three ways of
          // saying "no filters", above a list that was already showing
          // everything.
          if (active.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm + 2),
            Wrap(
              spacing: AppSpace.sm - 2,
              runSpacing: AppSpace.sm - 2,
              children: [
                for (final chip in active)
                  _ActiveFilter(
                    icon: chip.$1,
                    label: chip.$2,
                    onTap: openFilters,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// What the buyer has actually narrowed by, in reading order. Empty until
  /// they narrow something.
  List<(IconData, String)> _activeFilters(CarFilters f) {
    final fmt = NumberFormat('#,###', 'en');

    /// Says only what was actually set. A range with one end open reads as
    /// "from X" or "up to Y" rather than inventing the other end.
    String? range(
      num low,
      num high,
      num floor,
      num cap, {
      required String Function(num) show,
    }) {
      final hasLow = low > floor;
      final hasHigh = high < cap;
      if (hasLow && hasHigh) return '${show(low)}–${show(high)}';
      if (hasLow) return 'מ-${show(low)}';
      if (hasHigh) return 'עד ${show(high)}';
      return null;
    }

    final price = range(f.minPrice, f.maxPrice, CarFilters.priceFloor,
        CarFilters.priceCap,
        show: (v) => MoneyFormatter.format(v.round()));
    final year = range(
        f.minYear, f.maxYear, CarFilters.yearFloor, CarFilters.yearCap,
        show: (v) => '${v.round()}');
    final km = range(f.minKm, f.maxKm, CarFilters.kmFloor, CarFilters.kmCap,
        show: (v) => '${fmt.format(v.round())} ק"מ');

    return [
      if (f.area != null) (Icons.place_outlined, f.area!),
      if (f.make != null) (Icons.directions_car_outlined, f.model ?? f.make!),
      if (price != null) (Icons.payments_outlined, price),
      if (year != null) (Icons.event_outlined, year),
      if (km != null) (Icons.speed_outlined, km),
      if (f.fuel != null) (Icons.local_gas_station_outlined, f.fuel!),
      if (f.colorCat != null) (Icons.palette_outlined, f.colorCat!),
      if (f.maxHand != null) (Icons.people_outline, 'עד יד ${f.maxHand}'),
      if (f.ownership != null) (Icons.badge_outlined, f.ownership!),
      if (f.drivetrain != null) (Icons.route_outlined, f.drivetrain!),
      if (f.minSeats != null) (Icons.event_seat_outlined, '${f.minSeats}+ מושבים'),
      if (f.engineRange != null) (Icons.settings_outlined, '${f.engineRange} סמ"ק'),
    ];
  }
}

/// One thing the buyer has narrowed by. Tapping any of them reopens the sheet
/// that set them.
class _ActiveFilter extends StatelessWidget {
  const _ActiveFilter({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm + 2, vertical: AppSpace.sm - 1),
        decoration: BoxDecoration(
          color: context.colors.tealLight,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: context.colors.tealText),
            const SizedBox(width: AppSpace.xs + 1),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: context.colors.tealText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live search box that filters the car list by make/model/area/plate.
class _SearchField extends ConsumerStatefulWidget {
  const _SearchField();

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _set(String v) {
    ref.read(carSearchProvider.notifier).state = v;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final count = ref.watch(carFiltersProvider).activeCount;

    // One pill holding search and filter, rather than a field plus a separate
    // 52px square beside it. They are two halves of one question — "which
    // cars?" — and the square was reading as an unrelated third control.
    return Container(
      height: 48,
      padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        // On the old teal band, being borderless white was enough to define
        // the field. On the page colour it needs an edge or it dissolves.
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Row(
        children: [
          Icon(Icons.search, size: 20, color: context.colors.textSubtle),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onChanged: _set,
              style: AppText.body,
              // Not `.collapsed`: that sets `border` only, so the theme's
              // enabled/focused outline was drawn INSIDE this pill — a field
              // in a field. Every border is switched off explicitly.
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                // Not "או מספר רכב" any more. The plate left the search
                // haystack when it stopped being shown, and a placeholder
                // that offers a search nobody can perform is a promise the
                // app breaks on the first try.
                hintText: 'חיפוש לפי יצרן, דגם או אזור',
                hintStyle: AppText.body.copyWith(
                  color: context.colors.textSubtle,
                ),
              ),
            ),
          ),
          if (_controller.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              color: context.colors.textSubtle,
              tooltip: 'נקה חיפוש',
              onPressed: () {
                _controller.clear();
                _set('');
              },
            ),
          _FilterButton(
            count: count,
            onTap: () => showSearchFilterSheet(
              context,
              ref.read(activeCarsProvider).valueOrNull ?? const [],
            ),
          ),
        ],
      ),
    );
  }
}

/// Square button that opens the filter sheet, with an active-count badge.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: count == 0
          ? 'סינון'
          : count == 1
              ? 'סינון · מסנן אחד פעיל'
              : 'סינון · $count מסננים פעילים',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        // No chrome of its own — it lives inside the search pill now.
        child: SizedBox(
          width: 40,
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Icon(Icons.tune, size: 20, color: context.colors.textPrimary),
              if (count > 0)
                PositionedDirectional(
                  top: 3,
                  end: 3,
                  // Teal, not red. A filter count is a state the user chose,
                  // not a fault — red made "2 filters on" look like an error.
                  child: Container(
                    width: 15,
                    height: 15,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      // The fill token: this disc carries white digits at
                      // 9.5px. On `teal` that is 3.96:1 — a graphic ratio
                      // holding text, and the smallest text in the app.
                      color: context.colors.tealFill,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: context.colors.onBrand,
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterPills extends StatelessWidget {
  const _FilterPills({
    required this.filters,
    required this.selectedTypes,
    required this.onToggle,
  });

  final List<String> filters;
  final Set<String> selectedTypes;
  final void Function(String) onToggle;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final f = filters[i];
          final isActive = (selectedTypes.isEmpty && f == 'הכל') ||
              selectedTypes.contains(f);
          // Semantics: a bare GestureDetector told a screen reader neither
          // that this is a button nor which category is on.
          return Semantics(
            button: true,
            selected: isActive,
            child: GestureDetector(
            onTap: () => onToggle(f),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              // tealFill, NOT teal: white on the identity green is 3.96:1 —
              // the fourth time this pair was confused (see fill_token_test).
              decoration: BoxDecoration(
                color: isActive ? context.colors.tealFill : context.colors.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isActive ? context.colors.tealFill : context.colors.cardBorder,
                ),
              ),
              child: Text(
                f,
                style: TextStyle(
                  color: isActive ? context.colors.onBrand : context.colors.textMuted,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            ),
          );
        },
      ),
    );
  }
}

class _CarList extends StatelessWidget {
  const _CarList({
    required this.cars,
    required this.savedIds,
    required this.leading,
  });

  final List<CarModel> cars;
  final Set<String> savedIds;
  final List<Widget> leading;

  @override
  Widget build(BuildContext context) {
    return CarListView(
      cars: cars,
      // The section heading, with its count, is in [leading] — above the
      // search, so it names the whole section and not just the cards.
      leading: leading,
      cardBuilder: (car) => Consumer(builder: (context, ref, _) {
        return CarCard(
          car: car,
          saved: savedIds.contains(car.id),
          onToggleSave: () {
            // Guests can't save — invite them to sign in.
            if (ref.read(authStateProvider).valueOrNull == null) {
              ref.read(analyticsHelperProvider).guestPrompt('save');
              showLoginRequired(context, action: 'לשמור רכבים');
              return;
            }
            ref.read(toggleSavedProvider).call(
                  car.id,
                  !savedIds.contains(car.id),
                  price: car.price,
                );
          },
          onTap: () => context.push('/car/${car.id}'),
        );
      }),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.filtering = false, this.onClear});

  final bool filtering;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(filtering ? Icons.search_off : Icons.directions_car_outlined,
              size: 64, color: context.colors.textSubtle),
          const SizedBox(height: 12),
          Text(
            filtering ? 'לא נמצאו רכבים תואמים' : 'אין רכבים להצגה כרגע',
            style: TextStyle(color: context.colors.textMuted),
          ),
          if (filtering && onClear != null) ...[
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 18),
              label: const Text('נקה חיפוש וסינון'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 48, color: context.colors.errorRed),
          const SizedBox(height: 12),
          Text(AppStrings.errorGeneric,
              style: TextStyle(color: context.colors.textMuted)),
          const SizedBox(height: 12),
          TextButton(onPressed: onRetry, child: const Text(AppStrings.retry)),
        ],
      ),
    );
  }
}
