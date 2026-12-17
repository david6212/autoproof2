import '../../data/models/service_record.dart';

/// Whether an item is swapped out or only looked at.
enum MaintenanceAction { replace, inspect, rotate }

extension MaintenanceActionX on MaintenanceAction {
  String get verb => switch (this) {
        MaintenanceAction.replace => 'החלפה',
        MaintenanceAction.inspect => 'בדיקה',
        MaintenanceAction.rotate => 'החלפת מיקום',
      };
}

/// One line of a manufacturer's maintenance table.
///
/// A line is due by distance, by time, or by both — "whichever comes first",
/// which is how every maker words it. [firstKm] / [firstMonths] cover the
/// lines that start late and then repeat ("first at 150,000 km, then every
/// 75,000 km"); when absent the first due point is one full interval.
class MaintenanceItem {
  const MaintenanceItem({
    required this.id,
    required this.label,
    this.action = MaintenanceAction.replace,
    this.everyKm,
    this.everyMonths,
    this.firstKm,
    this.firstMonths,
    this.anchoredBy,
    this.fromOwner = false,
  });

  final String id;

  /// The owner typed this line in from their booklet, rather than it coming
  /// from the maker's table. Said on screen, because it changes whose word
  /// the alert rests on.
  final bool fromOwner;

  /// What it is, in Hebrew, as the owner would say it ("שמן מנוע ומסנן").
  final String label;
  final MaintenanceAction action;
  final int? everyKm;
  final int? everyMonths;
  final int? firstKm;
  final int? firstMonths;

  /// The kind of service record that resets this line, when there is one.
  ///
  /// Records are logged per visit, not per part, so only lines that map onto
  /// a whole visit can be anchored to what the owner actually did: the
  /// periodic service and the timing belt. Every other line is placed on the
  /// maker's own milestones, which is what the maker's table does too.
  final ServiceType? anchoredBy;

  bool get isValid =>
      label.trim().isNotEmpty &&
      ((everyKm ?? 0) > 0 || (everyMonths ?? 0) > 0);

  factory MaintenanceItem.fromJson(Map<String, dynamic> j) => MaintenanceItem(
        id: '${j['id'] ?? ''}',
        label: '${j['label'] ?? ''}',
        action: MaintenanceAction.values.firstWhere(
          (a) => a.name == j['action'],
          orElse: () => MaintenanceAction.replace,
        ),
        everyKm: _int(j['everyKm']),
        everyMonths: _int(j['everyMonths']),
        firstKm: _int(j['firstKm']),
        firstMonths: _int(j['firstMonths']),
        anchoredBy: j['anchoredBy'] == null
            ? null
            : ServiceType.values
                .where((t) => t.name == j['anchoredBy'])
                .firstOrNull,
      );
}

/// Where a schedule came from. Shown to the owner on every alert it raises.
///
/// The app states maintenance intervals only on someone's documented
/// authority: the maker's published table, or the owner's own service
/// booklet. A schedule without a source is not loaded at all.
class ScheduleSource {
  const ScheduleSource({
    required this.title,
    this.url,
    this.market = '',
    this.checkedAt,
    this.ownerEntered = false,
  });

  final String title;
  final String? url;

  /// The market the document was published for. Makers change intervals by
  /// region, so the owner is told which one this is.
  final String market;

  /// When somebody last read the document against this entry.
  final DateTime? checkedAt;

  /// The owner typed the interval in from their own booklet.
  final bool ownerEntered;

  /// One line for the screen: "לפי מדריך הבעלים של Tesla (אירופה)".
  String get label {
    if (ownerEntered) return 'לפי המרווח שהזנתם מספר השירות';
    return market.isEmpty ? 'לפי $title' : 'לפי $title ($market)';
  }
}

/// A manufacturer's maintenance table for a family of cars.
class MaintenanceSchedule {
  const MaintenanceSchedule({
    required this.id,
    required this.makeKeywords,
    this.modelKeywords = const [],
    this.fuel = const [],
    this.yearFrom,
    this.yearTo,
    required this.items,
    required this.source,
    this.note = '',
  });

  final String id;

  /// Substrings matched against the registry's make ("טסלה ארה\"ב").
  final List<String> makeKeywords;

  /// Substrings matched against the registry's model or commercial name.
  /// Empty means every model of the make.
  final List<String> modelKeywords;

  /// Fuel types this table applies to, as the registry writes them. Empty
  /// means any.
  final List<String> fuel;
  final int? yearFrom;
  final int? yearTo;
  final List<MaintenanceItem> items;
  final ScheduleSource source;

  /// A caveat the maker prints next to the table, shown under it.
  final String note;

  /// Whether this table describes the car in [gov] — a registry snapshot.
  bool matches(Map<String, dynamic> gov) {
    String norm(Object? v) => '${v ?? ''}'.toLowerCase().trim();
    final make = norm(gov['make']);
    if (make.isEmpty) return false;
    if (!makeKeywords.any((k) => make.contains(k.toLowerCase()))) {
      return false;
    }
    if (modelKeywords.isNotEmpty) {
      final names = '${norm(gov['model'])} ${norm(gov['commercialName'])}';
      if (!modelKeywords.any((k) => names.contains(k.toLowerCase()))) {
        return false;
      }
    }
    if (fuel.isNotEmpty) {
      final f = norm(gov['fuelType']);
      if (!fuel.any((k) => f.contains(k.toLowerCase()))) return false;
    }
    final year = gov['year'] is num
        ? (gov['year'] as num).toInt()
        : int.tryParse('${gov['year']}');
    if (yearFrom != null && (year == null || year < yearFrom!)) return false;
    if (yearTo != null && (year == null || year > yearTo!)) return false;
    return true;
  }

  /// The owner's own interval, typed in from the booklet they were given.
  ///
  /// This is the path for every car the bundled table does not cover, and it
  /// wins over the table when both exist: the booklet the importer handed
  /// over is written for the car as sold in Israel, the table may not be.
  factory MaintenanceSchedule.ownerInterval({int? km, int? months}) =>
      MaintenanceSchedule(
        id: 'owner',
        makeKeywords: const [],
        items: [
          MaintenanceItem(
            id: 'periodic',
            label: 'טיפול תקופתי',
            everyKm: (km ?? 0) > 0 ? km : null,
            everyMonths: (months ?? 0) > 0 ? months : null,
            anchoredBy: ServiceType.routine,
            fromOwner: true,
          ),
        ],
        source: const ScheduleSource(title: 'ספר השירות', ownerEntered: true),
      );

  /// This table with its periodic line replaced by [periodic].
  MaintenanceSchedule withPeriodic(MaintenanceItem periodic) =>
      MaintenanceSchedule(
        id: id,
        makeKeywords: makeKeywords,
        modelKeywords: modelKeywords,
        fuel: fuel,
        yearFrom: yearFrom,
        yearTo: yearTo,
        items: [periodic, ...items.where((i) => i.id != 'periodic')],
        source: source,
        note: note,
      );

  static MaintenanceSchedule? fromJson(Map<String, dynamic> j) {
    final src = j['source'];
    if (src is! Map) return null;
    final title = '${src['title'] ?? ''}'.trim();
    final url = '${src['url'] ?? ''}'.trim();
    // No document, no schedule. See [ScheduleSource].
    if (title.isEmpty || url.isEmpty) return null;
    final items = [
      for (final i in (j['items'] as List? ?? const []))
        if (i is Map) MaintenanceItem.fromJson(Map<String, dynamic>.from(i)),
    ].where((i) => i.isValid).toList();
    if (items.isEmpty) return null;
    List<String> strings(Object? v) =>
        [for (final s in (v as List? ?? const [])) '$s'];
    final makes = strings(j['makeKeywords']);
    if (makes.isEmpty) return null;
    return MaintenanceSchedule(
      id: '${j['id'] ?? ''}',
      makeKeywords: makes,
      modelKeywords: strings(j['modelKeywords']),
      fuel: strings(j['fuel']),
      yearFrom: _int(j['yearFrom']),
      yearTo: _int(j['yearTo']),
      items: items,
      note: '${j['note'] ?? ''}',
      source: ScheduleSource(
        title: title,
        url: url,
        market: '${src['market'] ?? ''}',
        checkedAt: DateTime.tryParse('${src['checkedAt'] ?? ''}'),
      ),
    );
  }
}

/// Every bundled table, and the one lookup the app needs from them.
class MaintenanceCatalog {
  const MaintenanceCatalog(this.schedules);

  static const empty = MaintenanceCatalog([]);

  final List<MaintenanceSchedule> schedules;

  factory MaintenanceCatalog.fromJson(Map<String, dynamic> j) =>
      MaintenanceCatalog([
        for (final s in (j['schedules'] as List? ?? const []))
          if (s is Map) MaintenanceSchedule.fromJson(Map<String, dynamic>.from(s)),
      ].whereType<MaintenanceSchedule>().toList());

  /// The schedule that applies to a car: the maker's table if one matches,
  /// with the owner's booklet interval taking over the periodic service when
  /// they entered one. Null when neither exists — and then the app says
  /// nothing about when the car is due, rather than guessing.
  MaintenanceSchedule? forVehicle(
    Map<String, dynamic>? gov, {
    int? ownerKm,
    int? ownerMonths,
  }) {
    final maker = gov == null
        ? null
        : schedules.where((s) => s.matches(gov)).firstOrNull;
    final hasOwner = (ownerKm ?? 0) > 0 || (ownerMonths ?? 0) > 0;
    if (!hasOwner) return maker;
    final owner =
        MaintenanceSchedule.ownerInterval(km: ownerKm, months: ownerMonths);
    if (maker == null) return owner;
    return maker.withPeriodic(owner.items.single);
  }
}

int? _int(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v');
}
