import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/fuel_report.dart';
import '../../../data/models/fuel_station.dart';
import '../../providers/fuel_report_provider.dart';
import '../../providers/gov_api_provider.dart';
import '../../widgets/app_bar_action.dart';
import '../../widgets/app_card.dart';
import '../../widgets/map_attribution.dart';
import '../../widgets/map_basemap.dart';
import '../../widgets/navigate_sheet.dart';
import '../../widgets/map_sheet.dart';
import '../../widgets/fuel_report_sheet.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/map_cluster.dart';
import '../../widgets/map_parts.dart';
import '../../widgets/glass.dart';
import 'inspectors_screen.dart' show userLocationProvider;

const _israelCenter = LatLng(31.7, 34.9);
const _distance = Distance();

/// Every legal public fuel station in Israel, on a map, nearest first.
///
/// **There are no prices here, and that is not an omission.** Israel publishes
/// no per-station fuel price anywhere: 95 octane is price-controlled and
/// therefore identical at every pump, and diesel is *not* controlled, so it
/// genuinely varies — and nobody publishes it. The only official figure that
/// exists is the refinery-gate reference inside [_AboutPrices], which is a
/// wholesale number before excise and VAT, roughly half of what a driver pays.
/// It is labelled as such rather than dressed up as a pump price.
class FuelStationsScreen extends ConsumerStatefulWidget {
  const FuelStationsScreen({super.key});

  @override
  ConsumerState<FuelStationsScreen> createState() => _FuelStationsScreenState();
}

class _FuelStationsScreenState extends ConsumerState<FuelStationsScreen> {
  final _mapController = MapController();

  /// Drives the draggable sheet, so the app-bar action can move it to a stop
  /// rather than being a second, competing mechanism.
  final _sheetController = DraggableScrollableController();

  final _searchController = TextEditingController();

  /// The sheet's own list controller, kept so a map tap can bring the list
  /// back to the top, where the tapped station's card is.
  ScrollController? _listScroll;

  bool _movedToUser = false;

  /// Moving the camera before the map exists throws, and the location often
  /// arrives before the station list does.
  bool _mapReady = false;
  double _zoom = 8;
  FuelStation? _selected;
  String _query = '';

  /// Sort by reported price instead of distance.
  bool _byPrice = false;

  /// Whether "about prices" is open.
  bool _aboutPrices = false;

  /// Empty means "every company".
  final _companies = <String>{};

  @override
  void dispose() {
    _mapController.dispose();
    _sheetController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Sends the sheet to a stop. Used by the app-bar action, so keyboard and
  /// screen-reader users get the same reach as a drag.
  void _moveSheet(double size) {
    if (!_sheetController.isAttached) return;
    _sheetController.animateTo(
      size,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  List<FuelStation> _filter(List<FuelStation> all) {
    final q = _query.trim();
    return all.where((s) {
      if (_companies.isNotEmpty && !_companies.contains(s.company)) return false;
      return matchesMapSearch(q, [s.company, s.name, s.city, s.address]);
    }).toList();
  }

  void _moveToUser() {
    final loc = ref.read(userLocationProvider).valueOrNull;
    if (loc == null || _movedToUser || !_mapReady) return;
    _movedToUser = true;
    _mapController.move(loc, 12);
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _companies.clear();
    });
  }

  void _openCluster(MapCluster<FuelStation> cluster) {
    if (cluster.isSingle) {
      setState(() => _selected = cluster.single);
      _mapController.move(cluster.point, 15);
      // The tapped station is pinned to the TOP of the list, so if the sheet
      // is pulled right down the tap would have no visible answer. Raise it
      // just enough to show the card, and only if it is below that already —
      // never yank a sheet the user deliberately opened wide.
      if (_sheetController.isAttached &&
          _sheetController.size < kSheetInitial) {
        _moveSheet(kSheetInitial);
      }
      final scroll = _listScroll;
      if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
      return;
    }
    final pts = cluster.points;
    final same = pts.every((p) =>
        (p.latitude - pts.first.latitude).abs() < 1e-6 &&
        (p.longitude - pts.first.longitude).abs() < 1e-6);
    if (same) {
      // fitCamera on a zero-extent set misbehaves; step in instead.
      _mapController.move(cluster.point, 15);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: pts,
        padding: const EdgeInsets.all(60),
        maxZoom: 16,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(fuelStationsProvider);
    final location = ref.watch(userLocationProvider);
    final me = location.valueOrNull;

    ref.listen(userLocationProvider, (_, __) => _moveToUser());

    return Scaffold(
      // The map runs under a glass title bar, and under the shell's glass
      // navigation below.
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: const Text('תחנות דלק'),
        actions: [
          AppBarAction(
            label: 'מפה מלאה',
            icon: Icons.open_in_full,
            onGlass: true,
            onPressed: () => _moveSheet(kSheetMin),
          ),
        ],
      ),
      body: async.when(
        loading: () => const MapLoading(),
        error: (_, __) => MapMessage(
          icon: Icons.cloud_off,
          text: 'לא ניתן לטעון את רשימת התחנות כרגע.\nבדקו את החיבור ונסו שוב.',
          actionLabel: 'נסו שוב',
          onAction: () => ref.invalidate(fuelStationsProvider),
        ),
        data: (all) {
          final list = _filter(all);
          return Stack(
            children: [
              // The map fills the body rather than taking a fixed slice, so
              // whatever the sheet uncovers is real map underneath.
              Positioned.fill(child: _map(list, me)),
              // Only once the answer is in: while it loads, "allow location"
              // would flash at people who already have.
              if (location.hasValue && me == null)
                const LocationHint(
                    text: 'אפשרו גישה למיקום כדי לראות את התחנות הקרובות אליכם'),
              DraggableScrollableSheet(
                controller: _sheetController,
                initialChildSize: kSheetInitial,
                minChildSize: kSheetMin,
                maxChildSize: kSheetMax,
                // Snapping, so a drag lands somewhere deliberate instead of
                // leaving the sheet at whatever height a finger stopped at.
                snap: true,
                snapSizes: kSheetStops,
                builder: (context, scrollController) {
                  _listScroll = scrollController;
                  return MapSheet(
                    child: _list(list, me, all, scrollController),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// The handful of operators worth offering as chips — the long tail is
  /// reachable through search.
  List<String> _topCompanies(List<FuelStation> all) {
    final tally = <String, int>{};
    for (final s in all) {
      if (s.company.isNotEmpty) tally[s.company] = (tally[s.company] ?? 0) + 1;
    }
    final sorted = tally.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in sorted.take(6)) e.key];
  }

  Widget _map(List<FuelStation> list, LatLng? me) {
    final cityMode = _zoom < kStreetZoom;
    final clusters = MapCluster.at<FuelStation>(_zoom, list);

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: me ?? _israelCenter,
            initialZoom: me != null ? 12 : 8,
            onMapReady: () {
              _mapReady = true;
              // The map may open zoomed in on the user, and no position event
              // announces that: without this the pins stay grouped for the
              // zoomed-out country view they never showed.
              _zoom = _mapController.camera.zoom;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() {});
              });
              _moveToUser();
            },
            onTap: (_, __) => setState(() => _selected = null),
            onPositionChanged: (camera, _) {
              // Clusters are computed per integer zoom, and this can fire
              // during layout — so the rebuild is deferred.
              final changed = camera.zoom.round() != _zoom.round();
              _zoom = camera.zoom;
              if (changed) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() {});
                });
              }
            },
          ),
          children: [
            const BasemapLayer(),
            MarkerLayer(
              markers: [
                for (final cluster in clusters)
                  Marker(
                    point: cluster.point,
                    width: cluster.isSingle && !cityMode ? MapPin.box : 62,
                    height: cluster.isSingle && !cityMode ? MapPin.box : 68,
                    child: GestureDetector(
                      onTap: () => _openCluster(cluster),
                      child: cluster.isSingle && !cityMode
                          ? MapPin(
                              icon: Icons.local_gas_station,
                              selected: _selected?.id == cluster.single.id,
                            )
                          : ClusterBubble(cluster: cluster),
                    ),
                  ),
                if (me != null)
                  Marker(point: me, width: 22, height: 22, child: const MeDot()),
              ],
            ),
            // Last child, so the credit draws over the tiles rather than
            // under a marker. Required by the ODbL, not optional.
            const MapAttribution(),
          ],
        ),
      ],
    );
  }

  Widget _list(
    List<FuelStation> list,
    LatLng? me,
    List<FuelStation> all,
    ScrollController scrollController,
  ) {
    final medians = ref.watch(fuelMediansProvider).valueOrNull ?? const {};
    final sorted = [...list];

    if (_byPrice) {
      // Only stations with a fresh report can be ranked by price at all, so
      // the unreported ones fall to the bottom rather than being silently
      // dropped — a station with no report is unknown, not expensive.
      sorted.sort((a, b) {
        final pa = medians[a.id], pb = medians[b.id];
        if (pa == null && pb == null) return 0;
        if (pa == null) return 1;
        if (pb == null) return -1;
        return pa.compareTo(pb);
      });
    } else if (me != null) {
      sorted.sort((a, b) => _distance
          .as(LengthUnit.Meter, me, LatLng(a.lat!, a.lng!))
          .compareTo(
              _distance.as(LengthUnit.Meter, me, LatLng(b.lat!, b.lng!))));
    }

    final reported = medians.keys.where((k) => list.any((s) => s.id == k)).length;

    return ListView.separated(
      // The sheet's controller, not one of ours — this is what links a scroll
      // at the top of the list into a drag of the whole sheet.
      controller: scrollController,
      padding: EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.sm, AppSpace.lg,
          AppSpace.xl + navClearance(context)),
      itemCount: sorted.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpace.md),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MapSearchField(
                  controller: _searchController,
                  hint: 'חיפוש לפי עיר, שם תחנה או חברה…',
                  onChanged: (v) => setState(() => _query = v),
                ),
                // The station tapped on the map, held at the top of the list
                // until it is dismissed — so a tap always has a visible answer
                // without covering the map.
                if (_selected != null) ...[
                  const SizedBox(height: AppSpace.md),
                  _StationCard(
                    station: _selected!,
                    me: me,
                    elevated: true,
                    onDismiss: () => setState(() => _selected = null),
                  ),
                ],
                const SizedBox(height: AppSpace.md),
                _FilterChips(
                  companies: _topCompanies(all),
                  selected: _companies,
                  onToggle: (c) => setState(() {
                    _companies.contains(c)
                        ? _companies.remove(c)
                        : _companies.add(c);
                  }),
                  byPrice: _byPrice,
                  // Offered only once somebody reported a price: until then it
                  // was a dead button at the top of every visit. Kept while it
                  // is on, so it can always be turned off.
                  onByPrice: medians.isEmpty && !_byPrice
                      ? null
                      : () => setState(() => _byPrice = !_byPrice),
                ),
                if (sorted.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.lg),
                  MapListHeading(
                    title: sorted.length == 1
                        ? 'תחנה אחת'
                        : '${sorted.length} תחנות',
                    // Never "the cheapest diesel" — only what drivers said.
                    order: _byPrice
                        ? 'לפי המחיר שדיווחו נהגים'
                        : me != null
                            ? 'הקרובות קודם'
                            : null,
                    source: 'מקור: משרד האנרגיה (data.gov.il)',
                  ),
                  // Only for the minority of stations anyone reported.
                  if (_byPrice)
                    Text(
                      reported == 0
                          ? 'אין דיווח מ-14 הימים האחרונים לתחנות האלה'
                          : reported == 1
                              ? 'לתחנה אחת מהן יש דיווח מ-14 הימים האחרונים'
                              : 'ל-$reported מהן יש דיווח מ-14 הימים האחרונים',
                      style: context.text.captionSubtle,
                    ),
                  const SizedBox(height: AppSpace.sm),
                  _AboutPrices(
                    open: _aboutPrices,
                    onToggle: () =>
                        setState(() => _aboutPrices = !_aboutPrices),
                  ),
                ],
                // Below the search, never instead of it: an empty result used
                // to replace the whole list, search field included, and left
                // no way to undo the search that emptied it.
                if (sorted.isEmpty)
                  MapMessage(
                    icon: Icons.search_off,
                    text: 'לא נמצאו תחנות שמתאימות לחיפוש.',
                    actionLabel: 'הציגו הכל',
                    onAction: _clearFilters,
                  ),
              ],
            ),
          );
        }
        return _StationCard(station: sorted[i - 1], me: me);
      },
    );
  }
}

/// Why no pump price is printed beside each station, folded to one line.
///
/// It used to stand open above the list: four lines about a wholesale figure,
/// read by everybody who only wanted the nearest station. The one official
/// price that exists is in here, stated for exactly what it is.
class _AboutPrices extends ConsumerWidget {
  const _AboutPrices({required this.open, required this.onToggle});

  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final price = ref.watch(dieselReferenceProvider).valueOrNull;
    final c = context.colors;

    return AppCard(
      padding: EdgeInsets.zero,
      color: c.tealLight,
      bordered: false,
      radius: AppRadius.lg,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpace.md),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 18, color: c.tealText2),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          'למה אין מחיר ליד כל תחנה?',
                          style: AppText.bodySm.copyWith(
                              color: c.tealText, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Icon(open ? Icons.expand_less : Icons.expand_more,
                          size: 20, color: c.tealText2),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpace.md, 0, AppSpace.md, AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'מחירי סולר אינם מפוקחים ואינם מתפרסמים לפי תחנה. '
                    'מחיר מופיע כאן רק כשנהגים דיווחו עליו, ואנחנו לא בודקים '
                    'את הדיווחים.',
                    style: AppText.bodySm.copyWith(color: c.tealText),
                  ),
                  if (price != null) ...[
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      'סולר בשער בית הזיקוק: '
                      '${MoneyFormatter.perLitre(price.shekelsPerLitre)} '
                      '(${price.monthLabel}). '
                      'זה מחיר סיטונאי לפני בלו ומע"מ, לא המחיר במשאבה.',
                      style: AppText.bodySm.copyWith(color: c.tealText),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One scrolling row: the price order, when there is one, then the companies.
class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.companies,
    required this.selected,
    required this.onToggle,
    required this.byPrice,
    required this.onByPrice,
  });

  final List<String> companies;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final bool byPrice;

  /// Null while nobody has reported a price.
  final VoidCallback? onByPrice;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // The row runs to the sheet's edge, so a cut-off chip says "scroll me".
      clipBehavior: Clip.none,
      child: Row(
        children: [
          if (onByPrice != null) ...[
            MapChip(
              label: 'המחיר שדווח',
              icon: Icons.sell_outlined,
              selected: byPrice,
              onTap: onByPrice,
            ),
            const SizedBox(width: AppSpace.sm),
          ],
          for (final (i, company) in companies.indexed) ...[
            if (i > 0) const SizedBox(width: AppSpace.sm),
            MapChip(
              label: company,
              selected: selected.contains(company),
              onTap: () => onToggle(company),
            ),
          ],
        ],
      ),
    );
  }
}

class _StationCard extends ConsumerWidget {
  const _StationCard({
    required this.station,
    required this.me,
    this.elevated = false,
    this.onDismiss,
  });

  final FuelStation station;
  final LatLng? me;
  final bool elevated;

  /// Shown as a close button when the card is the answer to a map tap, so the
  /// pinned card can be cleared without hunting for the map again.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final away = me == null
        ? null
        : _distance.as(
            LengthUnit.Meter, me!, LatLng(station.lat!, station.lng!));
    final tally = ref.watch(fuelTallyProvider(station.id)).valueOrNull;

    return AppCard(
      elevated: elevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconTile(icon: Icons.local_gas_station, size: 42),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(station.displayName,
                        style: AppText.subtitle
                            .copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(station.fullAddress, style: context.text.bodySmMuted),
                  ],
                ),
              ),
              if (away != null) ...[
                const SizedBox(width: AppSpace.sm),
                DistancePill(meters: away),
              ],
              if (onDismiss != null)
                IconButton(
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'סגרו',
                  icon: Icon(Icons.close, color: context.colors.textSubtle),
                  onPressed: onDismiss,
                ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          // No report is the normal case, and "no report" on card after card
          // said nothing the button below does not.
          if (tally?.newestAt != null) ...[
            _DieselLine(tally: tally!),
            const SizedBox(height: AppSpace.md),
          ],
          Row(
            children: [
              // Navigating is what most people came for; reporting a price is a
              // favour to other drivers, so it is the quieter of the two.
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                  icon: const Icon(Icons.directions_outlined, size: 18),
                  label: const Text('ניווט'),
                  // Was a Google Maps *search* link, which drops the reader on
                  // a pin and leaves them to press "directions" themselves.
                  // This offers Waze first, which is what most people here
                  // actually drive with.
                  onPressed: () => NavigateSheet.show(
                    context,
                    lat: station.lat,
                    lng: station.lng,
                    query: station.mapsQuery,
                    label: station.displayName,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                  icon: const Icon(Icons.sell_outlined, size: 18),
                  label: Text(tally?.myAgorot == null ? 'דווחו מחיר' : 'עדכנו'),
                  onPressed: () => showFuelReportSheet(
                    context,
                    ref,
                    station: station,
                    current: tally?.myAgorot,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What the crowd says about diesel here, or that it is too old to repeat.
///
/// The price is never stated on its own. It always carries how many drivers
/// reported it and when, because a bare number reads as something the app is
/// vouching for, and the app checked nothing.
class _DieselLine extends StatelessWidget {
  const _DieselLine({required this.tally});
  final FuelPriceTally tally;

  @override
  Widget build(BuildContext context) {
    final t = tally;
    final headline = t.headline;

    if (headline == null) {
      return Row(
        children: [
          Icon(Icons.help_outline, size: 16, color: context.colors.textSubtle),
          const SizedBox(width: AppSpace.xs),
          Expanded(
            child: Text(
              'הדיווח האחרון על מחיר סולר ישן מדי (${t.ageLabel})',
              style: context.text.captionSubtle,
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md, vertical: AppSpace.sm),
      decoration: BoxDecoration(
        color: context.colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.local_gas_station,
              size: 16, color: context.colors.tealText2),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              headline,
              style: AppText.bodySm.copyWith(
                  color: context.colors.tealText,
                  fontWeight: FontWeight.w600),
            ),
          ),
          if (!t.isConfident)
            Tooltip(
              message: 'מעט דיווחים — ייתכן שאינו מייצג',
              child: Icon(Icons.info_outline,
                  size: 15, color: context.colors.tealText2),
            ),
        ],
      ),
    );
  }
}
