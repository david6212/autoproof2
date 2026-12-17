import 'dart:math' as math;

/// How far a vehicle is from earning "תיק מתועד", as counts rather than a
/// verdict.
///
/// The badge itself is binary, and for a long time that was all the owner
/// could see: nothing at all until the day it appeared. Someone two records
/// and one month away looked exactly like someone who had never logged
/// anything, which is the worst place to hide progress — it is precisely the
/// owner who has started and could be persuaded to continue.
///
/// Every number here is counted from real records. Nothing is rounded up and
/// no step is granted for free: the badge's whole worth to a buyer is that it
/// cannot be performed, and a progress meter that flatters would be the first
/// crack in that.
class DocumentedProgress {
  const DocumentedProgress({required this.records, required this.months});

  /// Service records logged so far.
  final int records;

  /// Whole months between the first and last record.
  final int months;

  int get recordsNeeded =>
      math.max(0, Vehicle.documentedMinRecords - records);

  int get monthsNeeded => math.max(0, Vehicle.documentedMinMonths - months);

  /// Whether the badge is earned. Both halves are required.
  bool get earned => recordsNeeded == 0 && monthsNeeded == 0;

  /// Whether the owner has logged anything at all.
  ///
  /// Separates "not started" from "under way": someone with no records needs
  /// an invitation, someone with two needs to know how close they are.
  bool get started => records > 0;

  /// How much is documented, once the badge is earned: the count and how far
  /// back it reaches. "48 חודשים" is a true sentence nobody reads as four
  /// years, and an owner who kept a car eight years should see eight years.
  String get depthLabel {
    final count = records == 1 ? 'רשומה אחת' : '$records רשומות';
    final span = spanLabel;
    return span.isEmpty ? count : '$count · $span';
  }

  /// The span in the largest unit that is still true: months under a year,
  /// years above it. Empty when there is nothing to span.
  String get spanLabel {
    if (months <= 0) return '';
    if (months < 12) return months == 1 ? 'חודש' : '$months חודשים';
    final years = months ~/ 12;
    return years == 1 ? 'שנה' : '$years שנים';
  }

  /// How far along, 0..1 — the *lesser* of the two halves.
  ///
  /// Taking the minimum rather than an average is what makes the bar honest:
  /// six records in one week is not half a documented history, it is a full
  /// count with no span, and the badge is still far away.
  double get fraction {
    if (Vehicle.documentedMinRecords == 0 || Vehicle.documentedMinMonths == 0) {
      return 1;
    }
    final byRecords = records / Vehicle.documentedMinRecords;
    final byMonths = months / Vehicle.documentedMinMonths;
    return math.min(byRecords, byMonths).clamp(0.0, 1.0);
  }
}

/// How a vehicle entered the owner's garage.
enum AcquiredVia {
  manual, // the owner added a car they already had
  bonnetcheck, // bought through the app, inherited with its history
}

/// A car in someone's private garage — the "passport".
///
/// This is deliberately NOT a listing. A listing ([CarModel]) is public and
/// exists to be sold; a vehicle is private to its owner and exists to be lived
/// with. A vehicle can produce a listing (and points at it through
/// [activeCarId]) but it outlives every listing made from it, which is the
/// whole point: the service history has to survive the sale to be worth
/// anything to the next buyer.
class Vehicle {
  final String id;
  final String plate; // normalised: digits only, no dashes
  final String ownerId;
  final String nickname; // "האוטו של אמא"
  final Map<String, dynamic>? govSnapshot; // copied at add time
  final DateTime? govFetchedAt;

  /// Highest odometer reading ever recorded on this vehicle.
  ///
  /// Only advanced by ordinary service records — a correction record does not
  /// move it. That means a typo'd high reading stays until a later real
  /// service overtakes it. Accepted for now: the alternative is recomputing a
  /// max across the whole timeline on every write, and a reading that is too
  /// high is the safe direction to be wrong in (it can only block an entry,
  /// never invent mileage the car has not done).
  final int currentKm;

  final DateTime? purchaseDate;
  final int? purchasePrice;
  final AcquiredVia acquiredVia;
  final String? previousOwnerId; // the ownership chain
  final DateTime? transferredAt;

  /// The handover code this vehicle was claimed with, written by the buyer at
  /// claim time. The security rules read it back to verify the claim, so it is
  /// not decoration — without it an ownership change is refused.
  final String? claimedVia;

  final bool isListed;
  final String? activeCarId; // → cars/{id}

  // Denormalised from the services subcollection so the garage list and the
  // "תיק מתועד" badge cost no extra reads.
  final int serviceCount;
  final DateTime? firstServiceAt;
  final DateTime? lastServiceAt;

  /// Last time open recalls were checked for this plate. Throttles the check
  /// to once a day — the dataset does not change faster than that.
  final DateTime? lastRecallCheckAt;

  /// How many open service recalls the last check found.
  ///
  /// Stored rather than fetched on every open, because the throttle would
  /// otherwise mean "skip the check and show nothing", which reads to the
  /// owner as "no recalls" — the one wrong answer this field can give.
  final int openRecallCount;

  /// The maker's service interval, copied by the owner from the car's book.
  /// Either, both or neither. See `CarDue.nextService`.
  final int? serviceEveryKm;
  final int? serviceEveryMonths;

  /// An odometer reading typed between services.
  ///
  /// Kept apart from [currentKm], which service records and the listing check
  /// are measured against: a slip of a digit here must not refuse the next
  /// real record, and this one can simply be typed again, lower.
  final int? odometerKm;
  final DateTime? odometerAt;

  final DateTime createdAt;

  const Vehicle({
    required this.id,
    required this.plate,
    required this.ownerId,
    this.nickname = '',
    this.govSnapshot,
    this.govFetchedAt,
    this.currentKm = 0,
    this.purchaseDate,
    this.purchasePrice,
    this.acquiredVia = AcquiredVia.manual,
    this.previousOwnerId,
    this.transferredAt,
    this.claimedVia,
    this.isListed = false,
    this.activeCarId,
    this.serviceCount = 0,
    this.firstServiceAt,
    this.lastServiceAt,
    this.lastRecallCheckAt,
    this.openRecallCount = 0,
    this.serviceEveryKm,
    this.serviceEveryMonths,
    this.odometerKm,
    this.odometerAt,
    required this.createdAt,
  });

  /// What to call it where there is room for one line.
  String get displayName {
    final gov = govSnapshot ?? const {};
    final name = titleWith([gov['make'], gov['model']]
        .where((x) => x != null && '$x'.trim().isNotEmpty)
        .join(' ')
        .trim());
    return name.isEmpty ? 'הרכב שלכם' : name;
  }

  bool get hasServicePlan =>
      serviceEveryKm != null || serviceEveryMonths != null;

  /// The furthest the car is known to have gone. Zero when nobody said.
  int get knownKm => math.max(currentKm, odometerKm ?? 0);

  /// How long the documented history spans, in whole months.
  int get historySpanMonths {
    final first = firstServiceAt;
    final last = lastServiceAt;
    if (first == null || last == null) return 0;
    return last.difference(first).inDays ~/ 30;
  }

  /// The "תיק מתועד" badge: at least 3 records spanning at least 6 months.
  ///
  /// Both halves matter. Three receipts entered on the same evening say
  /// nothing about how the car was kept; three spread over half a year say
  /// someone has been logging it as they go. The badge is a statement about
  /// the existence of records, never about the condition of the car.
  ///
  /// Named constants rather than literals because the UI shows the owner how
  /// far off they are, and the two had drifted apart once already — the
  /// progress line hard-coded its own 3 and 6 next to this rule.
  static const documentedMinRecords = 3;
  static const documentedMinMonths = 6;

  DocumentedProgress get documentedProgress => DocumentedProgress(
        records: serviceCount,
        months: historySpanMonths,
      );

  bool get hasDocumentedHistory => documentedProgress.earned;

  /// Whether an open-recall check is due (never checked, or over a day ago).
  bool get needsRecallCheck {
    final last = lastRecallCheckAt;
    if (last == null) return true;
    return DateTime.now().difference(last).inHours >= 24;
  }

  /// Display name — the nickname if the owner gave one, otherwise the model.
  String titleWith(String fallback) =>
      nickname.trim().isNotEmpty ? nickname.trim() : fallback;

  factory Vehicle.fromFirestore(Map<String, dynamic> data, String id) {
    return Vehicle(
      id: id,
      plate: data['plate'] ?? '',
      ownerId: data['ownerId'] ?? '',
      nickname: data['nickname'] ?? '',
      govSnapshot: (data['govSnapshot'] as Map?)?.cast<String, dynamic>(),
      govFetchedAt: (data['govFetchedAt'] as dynamic)?.toDate(),
      currentKm: (data['currentKm'] ?? 0) is int
          ? (data['currentKm'] ?? 0)
          : int.tryParse('${data['currentKm']}') ?? 0,
      purchaseDate: (data['purchaseDate'] as dynamic)?.toDate(),
      purchasePrice: data['purchasePrice'] == null
          ? null
          : (data['purchasePrice'] is int
              ? data['purchasePrice']
              : int.tryParse('${data['purchasePrice']}')),
      acquiredVia: AcquiredVia.values.firstWhere(
        (v) => v.name == data['acquiredVia'],
        orElse: () => AcquiredVia.manual,
      ),
      previousOwnerId: data['previousOwnerId'],
      transferredAt: (data['transferredAt'] as dynamic)?.toDate(),
      claimedVia: data['claimedVia'],
      isListed: data['isListed'] == true,
      activeCarId: data['activeCarId'],
      serviceCount: (data['serviceCount'] ?? 0) is int
          ? (data['serviceCount'] ?? 0)
          : int.tryParse('${data['serviceCount']}') ?? 0,
      firstServiceAt: (data['firstServiceAt'] as dynamic)?.toDate(),
      lastServiceAt: (data['lastServiceAt'] as dynamic)?.toDate(),
      lastRecallCheckAt: (data['lastRecallCheckAt'] as dynamic)?.toDate(),
      openRecallCount: (data['openRecallCount'] ?? 0) is int
          ? (data['openRecallCount'] ?? 0)
          : int.tryParse('${data['openRecallCount']}') ?? 0,
      serviceEveryKm: (data['serviceEveryKm'] as num?)?.toInt(),
      serviceEveryMonths: (data['serviceEveryMonths'] as num?)?.toInt(),
      odometerKm: (data['odometerKm'] as num?)?.toInt(),
      odometerAt: (data['odometerAt'] as dynamic)?.toDate(),
      createdAt: (data['createdAt'] as dynamic)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'plate': plate,
        'ownerId': ownerId,
        'nickname': nickname,
        'govSnapshot': govSnapshot,
        'govFetchedAt': govFetchedAt,
        'currentKm': currentKm,
        'purchaseDate': purchaseDate,
        'purchasePrice': purchasePrice,
        'acquiredVia': acquiredVia.name,
        'previousOwnerId': previousOwnerId,
        'transferredAt': transferredAt,
        'claimedVia': claimedVia,
        'isListed': isListed,
        'activeCarId': activeCarId,
        'serviceCount': serviceCount,
        'firstServiceAt': firstServiceAt,
        'lastServiceAt': lastServiceAt,
        'lastRecallCheckAt': lastRecallCheckAt,
        'openRecallCount': openRecallCount,
        'serviceEveryKm': serviceEveryKm,
        'serviceEveryMonths': serviceEveryMonths,
        'odometerKm': odometerKm,
        'odometerAt': odometerAt,
        'createdAt': createdAt,
      };
}
