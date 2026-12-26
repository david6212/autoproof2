
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../widgets/map_cluster.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../data/models/inspection_center.dart';
import '../../widgets/app_bar_action.dart';
import '../../widgets/app_card.dart';
import '../../widgets/map_attribution.dart';
import '../../widgets/map_basemap.dart';
import '../../widgets/navigate_sheet.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/map_parts.dart';
import '../../widgets/map_sheet.dart';
import '../../providers/cars_provider.dart';
import '../../providers/gov_api_provider.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/glass.dart';

/// The user's current position, or null if unavailable / permission denied.
/// Used to center the map and find the nearest inspection center.
final userLocationProvider = FutureProvider<LatLng?>((ref) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return null;
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings:
          const LocationSettings(accuracy: LocationAccuracy.medium),
    );
    return LatLng(pos.latitude, pos.longitude);
  } catch (_) {
    return null;
  }
});

const _israelCenter = LatLng(31.7, 34.9);
const _distance = Distance();

/// Directory + live map of licensed pre-purchase inspection centers ("מכוני
/// בדיקה") from official Ministry of Transport data. Opens on a map centered on
/// the user's location so they can see which center is closest, Google-Maps
/// style, and switch to a distance-sorted list.
class InspectorsScreen extends ConsumerStatefulWidget {
  const InspectorsScreen({super.key, required this.carId});

  final String carId;

  @override
  ConsumerState<InspectorsScreen> createState() => _InspectorsScreenState();
}

class _InspectorsScreenState extends ConsumerState<InspectorsScreen> {
  final _searchController = TextEditingController();
  final _mapController = MapController();
  String _query = '';

  /// Drives the draggable sheet, so the app-bar action moves it to a stop
  /// rather than being a second, competing mechanism.
  final _sheetController = DraggableScrollableController();

  /// How much of the body the sheet currently covers. Only the foot controls
  /// listen, so a drag does not rebuild the map.
  final _sheetExtent =
      ValueNotifier<double>(kSheetInitial);

  /// The sheet's own list controller, kept so a map tap can bring the list
  /// back to the top, where the tapped centre's card is.
  ScrollController? _listScroll;

  bool _movedToUser = false;

  /// Moving the camera before the map exists throws, and the location often
  /// arrives before the list of centres does.
  bool _mapReady = false;
  InspectionCenter? _selected;
  double _zoom = 7;

  @override
  void initState() {
    super.initState();
    final area =
        ref.read(carByIdProvider(widget.carId)).valueOrNull?.area.trim() ?? '';
    if (area.isNotEmpty) {
      _searchController.text = area;
      _query = area;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _mapController.dispose();
    _sheetController.dispose();
    _sheetExtent.dispose();
    super.dispose();
  }

  void _moveSheet(double size) {
    if (!_sheetController.isAttached) return;
    _sheetController.animateTo(
      size,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  void _moveToUser() {
    final loc = ref.read(userLocationProvider).valueOrNull;
    if (loc == null || _movedToUser || !_mapReady) return;
    _movedToUser = true;
    _mapController.move(loc, 12);
  }

  /// Opens [center]'s card, wherever the choice came from.
  ///
  /// The card is pinned to the TOP of the list, so a sheet pulled down is
  /// raised and a scrolled list returns to its start; otherwise the tap has no
  /// visible answer. A sheet already open wider than that is left alone.
  void _select(InspectionCenter center) {
    setState(() => _selected = center);
    if (_sheetController.isAttached && _sheetController.size < kSheetInitial) {
      _moveSheet(kSheetInitial);
    }
    final scroll = _listScroll;
    if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
  }

  /// Whether anything on the map is still a grouped bubble rather than a pin —
  /// which is when the "tap a town or zoom in" hint earns its place.
  bool _anyClustered(List<InspectionCenter> centers) {
    if (_zoom < kStreetZoom) return true;
    final withCoords = centers.where((c) => c.hasCoords).toList();
    return MapCluster.at<InspectionCenter>(_zoom, withCoords)
        .any((c) => !c.isSingle);
  }

  List<InspectionCenter> _filter(List<InspectionCenter> all) {
    final q = _query.trim();
    if (q.isEmpty) return all;
    return all
        .where((c) => matchesMapSearch(q, [c.name, c.city, c.address]))
        .toList();
  }

  /// Distance from [me] to a center, or null if either is missing.
  double? _distanceTo(InspectionCenter c, LatLng? me) {
    if (me == null || !c.hasCoords) return null;
    return _distance.as(LengthUnit.Meter, me, LatLng(c.lat!, c.lng!));
  }

  void _goToNearest(List<InspectionCenter> centers, LatLng me) {
    InspectionCenter? best;
    double bestD = double.infinity;
    for (final c in centers) {
      final d = _distanceTo(c, me);
      if (d != null && d < bestD) {
        bestD = d;
        best = c;
      }
    }
    if (best != null) {
      _mapController.move(LatLng(best.lat!, best.lng!), 14);
      _select(best);
    }
  }

  @override
  Widget build(BuildContext context) {
    final centersAsync = ref.watch(inspectionCentersProvider);
    final location = ref.watch(userLocationProvider);
    final me = location.valueOrNull;

    // Once the user's location arrives, move the map to it.
    ref.listen(userLocationProvider, (_, __) => _moveToUser());

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: const Text('מכוני בדיקת רכב'),
        actions: [
          AppBarAction(
            label: 'מפה מלאה',
            icon: Icons.open_in_full,
            onGlass: true,
            onPressed: () => _moveSheet(kSheetMin),
          ),
        ],
      ),
      // Not the top: the map runs up under the glass bar.
      body: SafeArea(
        top: false,
        child: centersAsync.when(
          loading: () => const MapLoading(),
          error: (_, __) => MapMessage(
            icon: Icons.cloud_off,
            text: 'לא ניתן לטעון את רשימת המכונים כרגע.\nבדקו את החיבור ונסו שוב.',
            actionLabel: 'נסו שוב',
            onAction: () => ref.invalidate(inspectionCentersProvider),
          ),
          data: (all) {
            // The map keeps every centre, even while a search narrows the
            // list — otherwise typing a city name empties the map and there is
            // nothing left to orient by.
            final list = _filter(all);
            final onMap = list.isEmpty ? all : list;
            final clustered = _anyClustered(onMap);

            return LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;

                return NotificationListener<DraggableScrollableNotification>(
                  // Tracked through a ValueNotifier rather than setState: this
                  // fires every frame of a drag, and rebuilding the map at
                  // 60fps to move two buttons would make the drag stutter.
                  onNotification: (n) {
                    _sheetExtent.value = n.extent;
                    return false;
                  },
                  child: Stack(
                    children: [
                      Positioned.fill(child: _buildMap(onMap, me)),
                      // Only once the answer is in: while it loads, "allow
                      // location" would flash at people who already have.
                      if (location.hasValue && me == null)
                        const LocationHint(
                            text:
                                'אפשרו גישה למיקום כדי לראות את המכון הקרוב אליכם'),
                      Positioned.fill(
                        child: ValueListenableBuilder<double>(
                          valueListenable: _sheetExtent,
                          builder: (context, extent, child) => Padding(
                            padding:
                                EdgeInsets.only(bottom: height * extent),
                            child: child,
                          ),
                          child: _mapFootControls(onMap, me, clustered),
                        ),
                      ),
                      DraggableScrollableSheet(
                        controller: _sheetController,
                        initialChildSize: kSheetInitial,
                        minChildSize: kSheetMin,
                        maxChildSize: kSheetMax,
                        snap: true,
                        snapSizes: kSheetStops,
                        builder: (context, scrollController) {
                          _listScroll = scrollController;
                          return MapSheet(
                            child: _buildList(list, me, scrollController),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Zooms into a tapped cluster so it breaks apart into its member centers.
  void _openCluster(MapCluster<InspectionCenter> cluster) {
    setState(() => _selected = null);
    final pts = cluster.points;
    // A lone center — or several sharing one coordinate — has no extent to fit,
    // so just fly to it at street zoom.
    final spread = pts.any((p) =>
        p.latitude != pts.first.latitude || p.longitude != pts.first.longitude);
    if (!spread) {
      _mapController.move(cluster.point, 15);
      if (cluster.isSingle) {
        _select(cluster.single);
      }
      return;
    }
    _mapController.fitCamera(CameraFit.coordinates(
      coordinates: pts,
      padding: const EdgeInsets.all(70),
      maxZoom: 16,
    ));
  }

  /// The controls that live at the FOOT of the map: the two location buttons
  /// and the zoom hint, lifted clear of the sheet that would cover them. The
  /// map credit is not here: [MapAttribution] draws it at the top.
  Widget _mapFootControls(
    List<InspectionCenter> list,
    LatLng? me,
    bool anyClustered,
  ) {
    return Stack(
      children: [
        if (anyClustered)
          PositionedDirectional(
            bottom: 16,
            start: 12,
            // Clear of the two round buttons, which used to sit on its end.
            end: me == null ? 12 : 72,
            child: const Center(child: _ZoomHint()),
          ),
        if (me != null)
          PositionedDirectional(
            end: 12,
            bottom: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'nearest',
                  tooltip: 'המכון הקרוב אליי',
                  backgroundColor: context.colors.tealFill,
                  foregroundColor: context.colors.onBrand,
                  onPressed: () => _goToNearest(list, me),
                  child: const Icon(Icons.near_me),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'me',
                  tooltip: 'המיקום שלי',
                  backgroundColor: context.colors.surface,
                  foregroundColor: context.colors.tealText2,
                  onPressed: () => _mapController.move(me, 13),
                  child: const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildMap(List<InspectionCenter> list, LatLng? me) {
    final withCoords = list.where((c) => c.hasCoords).toList();
    final initial = me ??
        (withCoords.isNotEmpty
            ? LatLng(withCoords.first.lat!, withCoords.first.lng!)
            : _israelCenter);
    final initialZoom = me != null ? 12.0 : (withCoords.isNotEmpty ? 11.0 : 7.0);
    // Zoomed out: one labelled bubble per town (merged where they'd collide).
    // Zoomed in: individual street pins. Nothing overlaps at any zoom.
    final cityMode = _zoom < kStreetZoom;
    final clusters = MapCluster.at<InspectionCenter>(_zoom, withCoords);

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: initial,
            initialZoom: initialZoom,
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
              // Clusters are computed per integer zoom level, so only rebuild
              // when that changes. The callback can fire during layout, so the
              // rebuild is deferred rather than calling setState mid-build.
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
                  if (cluster.isSingle && !cityMode)
                    Marker(
                      point: cluster.point,
                      width: MapPin.box,
                      height: MapPin.box,
                      child: GestureDetector(
                        onTap: () => _select(cluster.single),
                        child: MapPin(
                          icon: Icons.build,
                          selected: _selected?.id == cluster.single.id,
                        ),
                      ),
                    )
                  else
                    Marker(
                      point: cluster.point,
                      width: 84,
                      height: 68,
                      child: GestureDetector(
                        onTap: () => _openCluster(cluster),
                        child: ClusterBubble(cluster: cluster),
                      ),
                    ),
                if (me != null)
                  Marker(
                    point: me,
                    width: 22,
                    height: 22,
                    child: const MeDot(),
                  ),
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

  Widget _buildList(List<InspectionCenter> list, LatLng? me,
      ScrollController scrollController) {
    // Sort by distance when we know where the user is.
    final sorted = [...list];
    if (me != null) {
      sorted.sort((a, b) {
        final da = _distanceTo(a, me) ?? double.infinity;
        final db = _distanceTo(b, me) ?? double.infinity;
        return da.compareTo(db);
      });
    }

    // The search moved in here with the list, so it is inside the sheet rather
    // than stacked above the map — the map is the header now.
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MapSearchField(
          controller: _searchController,
          hint: 'חיפוש לפי עיר או שם מכון…',
          onChanged: (v) => setState(() => _query = v),
        ),
        if (_selected != null) ...[
          const SizedBox(height: AppSpace.md),
          _CenterCard(
            center: _selected!,
            distance: _distanceTo(_selected!, me),
            elevated: true,
            onDismiss: () => setState(() => _selected = null),
          ),
        ],
        if (sorted.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
          child: MapListHeading(
            title: sorted.length == 1
                ? 'מכון מורשה אחד'
                : '${sorted.length} מכונים מורשים',
            order: me != null ? 'הקרובים קודם' : null,
            source: 'מקור: משרד התחבורה (data.gov.il)',
          ),
        ),
      ],
    );

    if (sorted.isEmpty) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          header,
          MapMessage(
            icon: Icons.search_off,
            text: _query.trim().isEmpty
                ? 'לא נמצאו מכונים.'
                : 'לא נמצאו מכונים לחיפוש "${_query.trim()}".',
            actionLabel: _query.trim().isEmpty ? null : 'הציגו הכל',
            onAction: () {
              _searchController.clear();
              setState(() => _query = '');
            },
          ),
        ],
      );
    }

    return ListView.builder(
      // The sheet's controller: this is what turns a scroll at the top of the
      // list into a drag of the whole sheet.
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemCount: sorted.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return header;
        final c = sorted[i - 1];
        return _CenterCard(center: c, distance: _distanceTo(c, me));
      },
    );
  }
}

/// Nudge telling the user that zooming in reveals individual centers.
class _ZoomHint extends StatelessWidget {
  const _ZoomHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: context.colors.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.12), blurRadius: 8),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.zoom_in, size: 15, color: context.colors.tealText2),
          const SizedBox(width: 5),
          Flexible(
            child: Text('הקישו על עיר או התקרבו כדי לראות את המכונים',
                style: context.text.micro.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.colors.tealText)),
          ),
        ],
      ),
    );
  }
}

class _CenterCard extends StatelessWidget {
  const _CenterCard({
    required this.center,
    this.distance,
    this.elevated = false,
    this.onDismiss,
  });

  final InspectionCenter center;
  final double? distance;
  final bool elevated;

  /// Shown as a close button when the card is the answer to a map tap, so the
  /// pinned card can be cleared without hunting for the map again.
  final VoidCallback? onDismiss;

  /// A town-centre pin is never handed over as a destination. One centre in
  /// five is placed that way, and the driver would be taken, confidently, to
  /// the middle of town instead of to the address printed on this card.
  void _navigate(BuildContext context) => NavigateSheet.show(
        context,
        lat: center.isExact ? center.lat : null,
        lng: center.isExact ? center.lng : null,
        query: center.mapsQuery,
        label: center.name,
      );

  Future<void> _launch(BuildContext context, Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('לא ניתן לפתוח את הפעולה')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: EdgeInsets.only(bottom: elevated ? 0 : AppSpace.md),
      elevated: elevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconTile(icon: Icons.build, size: 42),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(center.name,
                        style: AppText.subtitle
                            .copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(center.fullAddress, style: context.text.bodySmMuted),
                    if (center.hasPhone) ...[
                      const SizedBox(height: 2),
                      // Written out as well as behind the button: a computer
                      // has no dialler.
                      Text(center.phone,
                          textDirection: TextDirection.ltr,
                          style: context.text.bodySmMuted),
                    ],
                  ],
                ),
              ),
              if (distance != null) ...[
                const SizedBox(width: AppSpace.sm),
                DistancePill(meters: distance!, approximate: !center.isExact),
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
          const SizedBox(height: 12),
          Row(
            children: [
              if (center.hasPhone) ...[
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44)),
                    icon: const Icon(Icons.phone, size: 18),
                    label: const Text('התקשרו'),
                    onPressed: () => _launch(
                        context, Uri.parse('tel:${center.phoneDigits}')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: center.hasPhone
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(44)),
                        icon: const Icon(Icons.directions_outlined, size: 18),
                        label: const Text('ניווט'),
                        onPressed: () => _navigate(context),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(44)),
                        icon: const Icon(Icons.directions_outlined, size: 18),
                        label: const Text('ניווט'),
                        onPressed: () => _navigate(context),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

}
