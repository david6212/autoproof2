import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show BoxParentData, RenderShiftedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/car_compare.dart'
    show averageKmPerYear, averageKmYear, kmPerYear, kmPerYearHigh, kmPerYearLow;
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/odometer_check.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/constants/app_config.dart';
import '../../../core/constants/app_strings.dart';
import '../../../data/models/car_model.dart';
import '../../../app/router.dart';
import '../../providers/analytics_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../providers/chat_provider.dart';
import '../../../data/models/gov_data_model.dart';
import '../../providers/gov_api_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/car/active_warnings_section.dart';
import '../../widgets/car/car_active_warnings.dart';
import '../../widgets/car/demo_listing_notice.dart';
import '../../widgets/common/collapsible_section.dart';
import '../../widgets/share_listing_button.dart';
import '../../widgets/buyer_journey_card.dart';
import '../../widgets/car_notes_section.dart';
import '../../widgets/meetings_count_card.dart';
import '../../widgets/car_photo_gallery.dart';
import '../../widgets/login_required_sheet.dart';
import '../../widgets/plate_history_card.dart';
import '../../widgets/report_listing_sheet.dart';
import '../../widgets/car_card_widget.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/saved_check_icon.dart';
import '../../providers/analytics_consent_provider.dart';
import '../../providers/listing_stats_provider.dart';
import '../../widgets/spec_tile.dart';
import '../../widgets/documented_history_card.dart';
import '../../widgets/market_price_band.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/glass.dart';
import '../../widgets/escort_invite_card.dart';
import '../../widgets/icon_tile.dart';

class CarDetailScreen extends ConsumerWidget {
  const CarDetailScreen({super.key, required this.carId});

  final String carId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final carAsync = ref.watch(carByIdProvider(carId));

    return carAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      // A failed load is not a missing car. Saying "not found" for a lost
      // second of signal tells the reader the listing is gone.
      error: (_, __) => Scaffold(
        appBar: AppBar(),
        body: ErrorRetry(
          message: 'לא הצלחנו לטעון את המודעה',
          onRetry: () => ref.invalidate(carByIdProvider(carId)),
        ),
      ),
      data: (car) => car == null ? _error(context) : _Content(car: car),
    );
  }

  Widget _error(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline,
                size: 48, color: context.colors.errorRed),
            const SizedBox(height: 12),
            Text('הרכב לא נמצא',
                style: TextStyle(color: context.colors.textMuted)),
            const SizedBox(height: 12),
            TextButton(
                onPressed: () => popOrHome(context), child: const Text('חזרה')),
            ],
          ),
        ),
      ),
    );
  }
}

class _Content extends ConsumerStatefulWidget {
  const _Content({required this.car});
  final CarModel car;

  @override
  ConsumerState<_Content> createState() => _ContentState();
}

class _ContentState extends ConsumerState<_Content> {
  final _scroll = ScrollController();

  /// Marks the odometer panel so the finding at the top can send the reader to
  /// the evidence instead of restating it.
  final _odometerKey = GlobalKey();

  void _countView() =>
      ref.read(listingViewRecorderProvider).record(widget.car);

  @override
  void initState() {
    super.initState();
    _countView();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToOdometer() {
    final target = _odometerKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: 0.1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final car = widget.car;
    // Somebody arriving on a shared link may agree to measurement, or sign
    // in, while this page is already open.
    ref.listen(analyticsAllowedProvider, (_, allowed) {
      if (allowed) _countView();
    });
    ref.listen(authStateProvider, (_, user) {
      if (user.valueOrNull != null) _countView();
    });
    final savedIds = ref.watch(savedIdsProvider).valueOrNull ?? const {};
    final isSaved = savedIds.contains(car.id);

    return Scaffold(
      // The photo used to be the top of the screen and carried the back arrow
      // with it. It now sits below the findings, so the navigation moved into
      // a real app bar — a back arrow half a screen down is not a back arrow.
      // The page runs under a glass bar at the top and a floating glass
      // action bar at the bottom.
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: glassAppBar(
        context,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'חזרה',
          onPressed: () => popOrHome(context),
        ),
        actions: [ShareListingButton(car: car)],
      ),
      bottomNavigationBar: _ActionBar(car: car, isSaved: isSaved),
      body: SafeArea(
        top: false,
        bottom: false,
        // A Builder, because the bars' heights are handed to the body — this
        // State's own context sits above the Scaffold and would read zero,
        // leaving the top of the page under the glass title bar.
        child: Builder(builder: (context) => ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            16,
            8 + MediaQuery.paddingOf(context).top,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            // ---- LEVEL 1 · could stop a purchase --------------------------
            //
            // Findings first. Everything on this page was equally weighted
            // before, which handed the sorting work to a reader who is about
            // to spend tens of thousands of shekels. Nothing is hidden by
            // this order; it just stops pretending the tyre width and a
            // mileage mismatch deserve the same glance.
            // Above the findings, because a finding about an invented car is
            // not a finding. Everything below this line is fiction on a demo
            // listing, including the price.
            DemoListingNotice(car: car),
            if (car.status != CarStatus.active) _ClosedNotice(car: car),
            CarActiveWarnings(
              car: car,
              onShowOdometerSource: _scrollToOdometer,
            ),
            // Name, then price on its own line, large. Side by side they
            // fought for one row and a long model name squeezed the price.
            Text(car.title,
                style: AppText.h1.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: AppSpace.xs),
            // The price and how long it has been asked. The date wraps under it
            // at large text.
            Wrap(
              spacing: AppSpace.md,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  MoneyFormatter.format(car.price),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                    color: context.colors.tealText2,
                  ),
                ),
                // Not on a demo: its date is as invented as the rest of it.
                if (!car.isDemo && car.status == CarStatus.active)
                  Text(
                    CarCard.postedLabel(car.createdAt, DateTime.now()),
                    style: context.text.caption,
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            // The car itself, then the facts. The photo used to sit under the
            // seller card, most of a screen down; the findings still precede
            // it, and that has not changed.
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.xl),
              child: CarPhotoGallery(car: car, chrome: false),
            ),
            const SizedBox(height: 14),
            _StatsRow(car: car),
            // How many people already came this far.
            MeetingsCountCard(car: car),

            // ---- LEVEL 2 · affects price and decision --------------------
            //
            // What is known about THIS car, together and straight after it:
            // how far it was driven, who it is registered to, what the
            // registry answered. These were five separate pieces spread over
            // two screens, with the seating capacity above them all.
            const SizedBox(height: 14),
            KeyedSubtree(
              key: _odometerKey,
              child: _KnownAboutCar(car: car),
            ),
            // This plate's earlier listings. The test reading is in the card
            // above, so this one is here only when there is a past to show.
            _Spaced(PlateHistoryCard(
              car: car,
              showRollbackBanner: false,
              showOfficial: false,
            )),
            // Silent until there are 8 comparable listings, which with four
            // demo cars means silent today.
            _Spaced(MarketPriceBand(car: car)),
            // Who is selling, and what they say, in one place.
            const SizedBox(height: 14),
            _SellerCard(car: car),
            // The seller's own service log, when this listing came from a
            // passport. Renders nothing otherwise — most listings do not, and
            // saying so would read as an accusation rather than an absence.
            _Spaced(DocumentedHistoryCard(car: car)),
            if (car.fuel.isNotEmpty ||
                car.color.isNotEmpty ||
                car.spec != null) ...[
              const SizedBox(height: 24),
              _OfficialSpecs(car: car),
            ],
            // Bring somebody who knows engines. Off until the legal question
            // is answered, and then on every listing rather than only the
            // ones carrying a finding — see the card's own note.
            const _Spaced(EscortInviteCard()),
            // What visitors ticked after seeing the car.
            if (AppConfig.visitorNotesEnabled) ...[
              const SizedBox(height: 14),
              CarNotesSection(carId: car.id),
            ],

            // ---- LEVEL 3 · background, folded away -----------------------
            //
            // Every one of these keeps a summary while closed, so nobody has
            // to open a section to discover they did not want it.
            const SizedBox(height: 24),
            BuyerJourneyCard(carId: car.id, collapsible: true),
            const SizedBox(height: 14),
            CollapsibleSection(
              icon: Icons.gavel_outlined,
              title: 'הבהרה משפטית ודיווח',
              summary: 'מקורות הנתונים, ודיווח על מודעה',
              persistKey: 'legal',
              child: Column(
                children: [
                  const LiabilityNotice(),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton.icon(
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      label: const Text('דווחו על המודעה'),
                      style: TextButton.styleFrom(
                        foregroundColor: context.colors.textMuted,
                      ),
                      onPressed: () =>
                          showReportListing(context, ref, carId: car.id),
                    ),
                  ),
                ],
              ),
            ),
          ],
        )),
      ),
    );

  }
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.car});
  final CarModel car;

  static final _fmt = NumberFormat('#,###', 'en');

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.speed, '${_fmt.format(car.km)} ק"מ'),
      (Icons.event, '${car.year}'),
      (Icons.people_outline, car.handLabel),
      (Icons.place_outlined, car.area),
    ];
    return AppCard(
      padding: const EdgeInsets.symmetric(
          vertical: AppSpace.lg, horizontal: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final it in items)
            Expanded(
              child: Column(
                children: [
                  IconTile(icon: it.$1, size: 36),
                  const SizedBox(height: AppSpace.sm),
                  Text(it.$2,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: AppText.bodySm
                          .copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Official specs copied from data.gov.il at listing time.
class _OfficialSpecs extends StatelessWidget {
  const _OfficialSpecs({required this.car});
  final CarModel car;

  /// Engine, as one readable line: the fuel and the capacity together
  /// (`בנזין 1998 סמ"ק`). Electric models have no capacity at all, so they
  /// simply read `חשמלי` rather than claiming a missing number.
  String? _engine() {
    final cc = car.spec?.engineCc;
    if (car.fuel.isEmpty && cc == null) return null;
    if (cc == null) return car.fuel;
    return '${car.fuel} $cc סמ"ק'.trim();
  }

  @override
  Widget build(BuildContext context) {
    final spec = car.spec;
    final engine = _engine();

    final tiles = <SpecTile>[
      if (engine != null)
        SpecTile(
            icon: Icons.local_gas_station_outlined,
            label: 'סוג מנוע',
            value: engine),
      if (spec?.seats != null)
        SpecTile(
            icon: Icons.event_seat_outlined,
            label: 'מקומות ישיבה',
            value: '${spec!.seats} מושבים'),
      if (spec != null)
        SpecTile(
            icon: Icons.settings_outlined,
            label: 'תיבת הילוכים',
            value: spec.automatic ? 'אוטומטית' : 'ידנית'),
      if (spec?.drivetrain.isNotEmpty ?? false)
        SpecTile(
            icon: Icons.route_outlined, label: 'הנעה', value: spec!.drivetrain),
      if (car.color.isNotEmpty)
        SpecTile(
            icon: Icons.palette_outlined, label: 'צבע', value: car.color),
    ];

    if (tiles.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The provenance stays attached to the specs. It used to be carried by
        // the green wash the tiles replaced, and dropping it would leave
        // official figures looking like something the seller typed in. On a
        // demo listing these figures ARE something someone typed in, and the
        // badge says which.
        Wrap(
          spacing: AppSpace.md,
          runSpacing: AppSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('מפרט הרכב',
                style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
            DataSourceBadge(
              source: car.isDemo ? DataSource.demo : DataSource.official,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        SpecTileGrid(tiles: tiles),
      ],
    );
  }
}

/// A gap above a card that may turn out to hold nothing, without leaving the
/// gap behind when it does.
class _Spaced extends SingleChildRenderObjectWidget {
  const _Spaced(Widget child) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSpaced();
}

class _RenderSpaced extends RenderShiftedBox {
  _RenderSpaced() : super(null);
  static const _gap = 14.0;

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    final gap = child.size.height > 0 ? _gap : 0.0;
    (child.parentData! as BoxParentData).offset = Offset(0, gap);
    size = constraints
        .constrain(Size(child.size.width, child.size.height + gap));
  }
}

/// What is known about this particular car: how far it was driven, how it is
/// registered, what the registry answered, and the way into the full record.
///
/// Was "תובנות שווי" — insights about VALUE, over a card that never said a
/// thing about value — and tagged the mileage "ממוצע" without saying whose.
/// The comparison now carries its figure and its source.
class _KnownAboutCar extends ConsumerWidget {
  const _KnownAboutCar({required this.car});
  final CarModel car;

  static final _fmt = NumberFormat('#,###', 'en');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A car from this year has no whole year to average over.
    final hasYears = DateTime.now().year > car.year;
    final perYear = kmPerYear(car);

    final String kmTag;
    final Color kmBg, kmFg;
    if (perYear < kmPerYearLow) {
      kmTag = 'מתחת לממוצע';
      kmBg = context.colors.tealLight;
      kmFg = context.colors.tealText;
    } else if (perYear <= kmPerYearHigh) {
      kmTag = 'סביב הממוצע';
      kmBg = context.colors.background;
      kmFg = context.colors.textMuted;
    } else {
      kmTag = 'מעל הממוצע';
      kmBg = context.colors.warnBg;
      kmFg = context.colors.warnText;
    }

    // The same reading and the same rule as the finding at the top, which
    // sends the reader here for its evidence.
    final gov = listingGov(ref, car).valueOrNull;
    final testKm = OdometerCheck.officialReading(gov?.lastTestKm);
    final below =
        OdometerCheck.belowOfficial(officialKm: testKm, currentKm: car.km);
    final testedAt = gov?.lastTestDate;

    final ownership = car.ownership.trim();
    final isPrivate = car.isPrivateOwnership;

    final rows = <Widget>[
      if (testKm != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _insightRow(
              context,
              icon: Icons.fact_check_outlined,
              label: 'ק"מ בטסט האחרון',
              value: '${_fmt.format(testKm)} ק"מ',
              tag: below ? 'גבוה מהמודעה' : 'תואם למודעה',
              tagBg: below ? context.colors.errorBg : context.colors.tealLight,
              tagFg: below ? context.colors.errorRed : context.colors.tealText,
            ),
            const SizedBox(height: AppSpace.xs),
            // Naming the source is a licence obligation, not a nicety.
            Text(
              testedAt == null
                  ? 'מקור: משרד התחבורה.'
                  : 'מקור: משרד התחבורה, טסט ב-${DateFormatter.format(testedAt)}.',
              style: context.text.micro,
            ),
          ],
        ),
      if (hasYears)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _insightRow(
              context,
              icon: Icons.speed,
              label: 'ק"מ ממוצע לשנה',
              value: '${_fmt.format(perYear)} ק"מ',
              tag: kmTag,
              tagBg: kmBg,
              tagFg: kmFg,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'להשוואה: רכב פרטי בישראל נסע בממוצע '
              '${_fmt.format(averageKmPerYear)} ק"מ ב-$averageKmYear (למ"ס).',
              style: context.text.micro,
            ),
          ],
        ),
      if (ownership.isNotEmpty)
        _insightRow(
          context,
          icon: Icons.badge_outlined,
          label: 'סוג בעלות',
          value: ownership,
          // "פרטי" beside "פרטי" said one thing twice.
          tag: isPrivate ? null : 'שימוש מסחרי',
          tagBg: context.colors.warnBg,
          tagFg: context.colors.warnText,
        ),
    ];

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    IconTile(icon: Icons.insights_outlined),
                    SizedBox(width: AppSpace.sm + 2),
                    Expanded(
                        child: Text('מה ידוע על הרכב', style: AppText.title)),
                  ],
                ),
                for (final row in rows) ...[
                  const SizedBox(height: AppSpace.md),
                  row,
                ],
                _ChecksPerformedNote(car: car),
                _RegistryAsOf(car: car),
                _RegistryUnreachableNote(car: car),
              ],
            ),
          ),
          Divider(height: 1, color: context.colors.cardBorder),
          _HistoryLink(carId: car.id),
        ],
      ),
    );
  }

  Widget _insightRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required String? tag,
    required Color tagBg,
    required Color tagFg,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: context.colors.teal),
        const SizedBox(width: AppSpace.sm),
        // Wraps as a whole: at large text the value drops to its own line
        // instead of breaking the label in two.
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.sm,
            runSpacing: AppSpace.xs,
            children: [
              Text(label, style: context.text.bodySmMuted),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                children: [
                  Text(value,
                      style: AppText.bodySm
                          .copyWith(fontWeight: FontWeight.w700)),
                  if (tag != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                          color: tagBg,
                          borderRadius: BorderRadius.circular(AppRadius.pill)),
                      child: Text(tag,
                          style: context.text.micro.copyWith(
                              fontWeight: FontWeight.w700, color: tagFg)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SellerCard extends StatelessWidget {
  const _SellerCard({required this.car});
  final CarModel car;

  SellerType get sellerType => car.sellerType;

  /// All three describe what the SELLER said, never what the registry says.
  ///
  /// The private line used to read "הרכב רשום כבעלות פרטית במרשם",
  /// which is a claim about a state record — and `sellerType` is a radio
  /// button the seller picks when publishing. `AppStrings.checkScopeNote`,
  /// printed ten lines below it in the same card, already said the opposite:
  /// "המוכר סומן לפי הסיווג שבחר. לא אימתנו את זהותו ולא את בעלותו על הרכב."
  ///
  /// The registry's own ownership class has its own row, in שימוש ובעלות,
  /// where it is read from the lookup rather than from a form.
  String get _subtitle => switch (sellerType) {
        SellerType.private => 'המוכר מסר שהרכב שלו',
        SellerType.agent => 'סוכן — מוכר בשם בעל הרכב',
        SellerType.dealer => 'סוחר / מגרש רכב',
      };

  IconData get _icon => switch (sellerType) {
        SellerType.private => Icons.person_outline_rounded,
        SellerType.agent => Icons.handshake_outlined,
        SellerType.dealer => Icons.storefront_outlined,
      };

  @override
  Widget build(BuildContext context) {
    // A plain card. The green fill and the shield on a second copy of the
    // label made a seller's own answer look like something we had verified,
    // right above the line saying we had not.
    final text = car.description.trim();
    final reason = car.reasonForSelling.trim();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon: _icon, size: 40),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sellerType.label,
                        style: AppText.subtitle
                            .copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(_subtitle, style: context.text.bodySmMuted),
                  ],
                ),
              ),
            ],
          ),
          // States the limits of the check right where the label is read, so
          // the label can never be mistaken for identity or ownership proof.
          // Not on a demo: nothing there was compared with any registry.
          if (!car.isDemo) ...[
            const SizedBox(height: AppSpace.md),
            Text(AppStrings.checkScopeNote, style: context.text.micro),
          ],
          // Their own words, under who they are: they were two cards apart,
          // with the registry's figures in between.
          if (text.isNotEmpty || reason.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Divider(height: 1, color: context.colors.cardBorder),
          ],
          if (text.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Text(text, style: AppText.body.copyWith(height: 1.5)),
          ],
          if (reason.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Text('סיבת המכירה',
                style: AppText.bodySm.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(reason, style: context.text.bodySmMuted),
          ],
        ],
      ),
    );
  }
}

/// Over a listing that is no longer for sale.
///
/// The page stays readable — people saved it, or were sent the link — but
/// until 12/2026 it looked exactly like a live one, price and message button
/// and all.
class _ClosedNotice extends StatelessWidget {
  const _ClosedNotice({required this.car});
  final CarModel car;

  @override
  Widget build(BuildContext context) {
    final sold = car.status == CarStatus.sold;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.lg),
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: context.colors.warnBg,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(sold ? Icons.sell_outlined : Icons.visibility_off_outlined,
              size: 22, color: context.colors.warnText),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sold ? 'הרכב סומן כנמכר' : 'המודעה הוסרה',
                    style: AppText.subtitle.copyWith(
                        fontWeight: FontWeight.w800,
                        color: context.colors.warnText)),
                const SizedBox(height: 2),
                Text('הרכב כבר לא מוצע למכירה כאן. הפרטים נשארו לעיון בלבד.',
                    style: AppText.bodySm
                        .copyWith(color: context.colors.warnText)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The foot of the "what is known" card: the whole official record.
class _HistoryLink extends StatelessWidget {
  const _HistoryLink({required this.carId});

  /// The listing id. It used to be the plate, which put the number in the
  /// address bar of every buyer who tapped through — and in any link they
  /// then shared.
  final String carId;

  @override
  Widget build(BuildContext context) {
    // A row and not a button: a second full-width button here competed with
    // the one in the action bar, which is the screen's primary action.
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => context.push('/car/$carId/history'),
        borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(AppRadius.xl)),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg, vertical: AppSpace.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('היסטוריית רכב רשמית',
                        style: AppText.bodySm.copyWith(
                            fontWeight: FontWeight.w800,
                            color: context.colors.tealText2)),
                    const SizedBox(height: 2),
                    Text('ק"מ בטסט, טסט, בעלויות וריקולים',
                        style: context.text.caption),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.tealText2),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionBar extends ConsumerWidget {
  const _ActionBar({required this.car, required this.isSaved});
  final CarModel car;
  final bool isSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final barPadding =
        EdgeInsets.fromLTRB(10, 0, 10, safeBottom > 10 ? safeBottom : 10);
    final uid = ref.watch(authStateProvider).valueOrNull?.uid;

    // Two readers for whom "send a message" is the wrong button: there is
    // nothing left to ask about a car that was sold, and a seller on their own
    // page was opening a chat with themselves.
    final closed = car.status != CarStatus.active;
    if (closed || uid == car.sellerId) {
      return Padding(
        padding: barPadding,
        child: Glass(
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(9),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.tealFill,
              minimumSize: const Size.fromHeight(50),
            ),
            icon: Icon(closed ? Icons.search : Icons.tune),
            label: Text(closed ? 'לרכבים אחרים למכירה' : 'לניהול המודעה שלי'),
            onPressed: () => context.go(closed ? '/home' : '/seller/listing'),
          ),
        ),
      );
    }

    return Padding(
      padding: barPadding,
      child: Glass(
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.all(9),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: context.colors.tealFill,
                  minimumSize: const Size.fromHeight(50),
                ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('שלחו הודעה'),
                onPressed: () async {
                  // Guests can't open a chat — invite them to sign in.
                  final isGuest =
                      ref.read(authStateProvider).valueOrNull == null;
                  if (isGuest) {
                    ref.read(analyticsHelperProvider).guestPrompt('chat');
                    showLoginRequired(context, action: 'לשלוח הודעה');
                    return;
                  }
                  try {
                    final chatId =
                        await ref.read(openChatForCarProvider).call(car);
                    if (!context.mounted) return;
                    if (chatId == null) {
                      showLoginRequired(context, action: 'לשלוח הודעה');
                      return;
                    }
                    ref.read(analyticsHelperProvider).chatStarted();
                    context.push('/chat/$chatId');
                  } catch (e) {
                    if (!context.mounted) return;
                    final blocked = ref
                        .read(blockedUidsProvider)
                        .contains(car.sellerId);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(blocked
                              ? 'חסמתם את המוכר הזה. אפשר לבטל את החסימה '
                                  'במסך הצ\'אטים.'
                              : 'לא ניתן לפתוח צ\'אט כרגע. נסו שוב.')),
                    );
                  }
                },
              ),
            ),
            const SizedBox(width: 10),
            _RoundAction(
              icon: Icons.build_outlined,
              tooltip: 'מכוני בדיקה לרכב הזה',
              onTap: () => context.push('/inspectors/${car.id}'),
            ),
            const SizedBox(width: 8),
            _RoundAction(
              icon: Icons.check_rounded,
              tooltip: isSaved ? 'הסרה מהשמורים' : 'שמירת הרכב',
              iconWidget: SavedCheckIcon(
                size: 22,
                filled: isSaved,
                color:
                    isSaved ? context.colors.teal : context.colors.textMuted,
              ),
              onTap: () {
                // Saving requires an account — prompt guests to sign in.
                final isGuest =
                    ref.read(authStateProvider).valueOrNull == null;
                if (isGuest) {
                  ref.read(analyticsHelperProvider).guestPrompt('save');
                  showLoginRequired(context, action: 'לשמור רכבים');
                  return;
                }
                ref
                    .read(toggleSavedProvider)
                    .call(car.id, !isSaved, price: car.price);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.iconWidget,
  });
  final IconData icon;
  final VoidCallback onTap;

  /// Both buttons are icons alone, so without this a screen reader announced
  /// two unnamed buttons beside "שלחו הודעה".
  final String tooltip;

  /// Drawn instead of [icon] when the mark isn't a Material glyph.
  final Widget? iconWidget;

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
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: context.colors.cardBorder),
            ),
            // Centred: a fixed-size Container gives its child TIGHT
            // constraints, which stretched the painted check to all 50px —
            // the same bug the home header had.
            child: Center(
              child: iconWidget ??
                  Icon(icon, color: context.colors.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

/// What was checked, when nothing came back.
///
/// This replaced a green banner with a verified-shield icon reading "אין דגלים
/// אדומים רשמיים". The wording there was careful — it spoke about the records,
/// not the car — but it was the most prominent thing on the page, and what it
/// looked like was approval. Absence of a record is not a clean bill of
/// health, and the app cannot afford to be read as saying otherwise.
///
/// Deleting it outright was the other option. It loses something real: the
/// five-dataset check is most of what separates this from a classifieds board,
/// and a buyer has no way to know it happened. So the fact survives, and
/// everything that made it look like a verdict is gone — grey micro type, no
/// icon, no fill, and a closing clause that says what it is not.
///
/// When the registry data on this listing was taken.
///
/// Shown always, and never rounded to "recently". The buyer is looking at a
/// stored answer rather than a live one — that is the price of not handing
/// every visitor the plate — and a stored answer presented without its date
/// is the same claim as a live one.
class _RegistryAsOf extends StatelessWidget {
  const _RegistryAsOf({required this.car});

  final CarModel car;

  @override
  Widget build(BuildContext context) {
    final at = car.govCheckedAt;
    if (at == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Text(
        'נתוני מרשם הרכב נבדקו ב-${DateFormatter.format(at)}. '
        'המוכר יכול לרענן אותם.',
        style: context.text.micro,
      ),
    );
  }
}

/// Renders nothing until the registry answers, and nothing at all when there
/// are findings: they are already at the top of the page, and a line about
/// what was clean underneath them would read as an argument with them.
///
/// "Are there findings" is asked of [CarActiveWarnings.collect] rather than
/// worked out here. This note used to re-derive the registry rules for itself,
/// which held until the relisting checks were added to one copy and not the
/// other — and then a listing whose only finding was a duplicate advert
/// rendered the finding at the top and a clean bill of health below it.
///
/// Context-tier records do not count. They are not findings and nothing about
/// them contradicts a clean registry check.
class _ChecksPerformedNote extends ConsumerWidget {
  const _ChecksPerformedNote({required this.car});

  final CarModel car;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gov = listingGov(ref, car).valueOrNull;
    if (gov == null) return const SizedBox.shrink();

    final anyFinding = CarActiveWarnings.collect(ref, car)
        .any((w) => w.severity != WarningSeverity.info);
    if (anyFinding) return const SizedBox.shrink();

    // Name only the datasets that actually answered. Any endpoint can fail on
    // its own, and listing a check we never completed would be the exact claim
    // this line exists to avoid making.
    final checked = <String>[
      if (gov.answered(GovDataset.history)) 'שינוי מבנה',
      if (gov.answered(GovDataset.recalls)) 'קריאת שירות פתוחה',
      if (gov.answered(GovDataset.offRoad)) 'ירידה מהכביש',
    ];

    // Every dataset failed, so there is nothing to report having checked.
    if (checked.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'נבדקו מאגרי משרד התחבורה. לא נמצאו בהם רישומי '
            '${_list(checked)}. היעדר רישום אינו אישור לתקינות הרכב.',
            style: context.text.micro,
          ),
          if (gov.missingDatasets.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'חלק ממאגרי משרד התחבורה לא נענו בבדיקה הזאת, '
              'ולכן אין לנו מה לומר עליהם.',
              style: context.text.micro,
            ),
          ],
        ],
      ),
    );
  }

  /// "א, ב ו-ג" — Hebrew list punctuation, so a shrunken list still reads.
  static String _list(List<String> items) {
    if (items.length == 1) return items.first;
    return '${items.take(items.length - 1).join(', ')} ו${items.last}';
  }
}


/// Says so when the registry could not be reached.
///
/// Before this, an outage was invisible: the odometer comparison, the recall
/// check and the official spec simply were not on the page, and nothing said
/// why. On an app whose entire argument is "here is what the state records
/// say", silence is the worst available answer — the reader cannot tell a car
/// with no history from a lookup that never happened, and neither can they
/// tell that trying again might work.
///
/// Deliberately quiet: one line and a retry, in muted type. It is a report on
/// our own plumbing, not a finding about the car, and it must not compete with
/// the ones that are.
class _RegistryUnreachableNote extends ConsumerWidget {
  const _RegistryUnreachableNote({required this.car});

  final CarModel car;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A listing with a stored answer has nothing to be unreachable about —
    // the data came with it.
    if (car.govSnapshot != null) return const SizedBox.shrink();
    // Neither has one with no plate to look up. `cars/{id}` stopped carrying
    // the plate when it went to the seller-only subdocument, so every listing
    // published before snapshots — and every demo listing, whose plate is
    // registered to nobody — arrives here with an empty string. The provider
    // fails on it, and the reader was told the registry could not be reached
    // and offered a retry that could never succeed. Blaming our own plumbing
    // for something that never happened is the same false claim as blaming
    // the car.
    if (car.plate.isEmpty) return const SizedBox.shrink();
    final lookup = ref.watch(govDataForPlateProvider(car.plate));
    if (!lookup.hasError) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Container(
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: context.colors.background,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: context.colors.cardBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 16, color: context.colors.textSubtle),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                'לא הצלחנו להגיע למרשם הרכב, ולכן הנתונים הרשמיים אינם '
                'מוצגים כאן. זה לא אומר דבר על הרכב עצמו.',
                style: context.text.micro,
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                foregroundColor: context.colors.tealText2,
              ),
              onPressed: () =>
                  ref.invalidate(govDataForPlateProvider(car.plate)),
              child: const Text('נסו שוב', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }
}
