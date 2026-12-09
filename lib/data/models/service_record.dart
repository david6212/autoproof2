enum ServiceType {
  routine,
  repair,
  tires,
  brakes,
  timingBelt,
  test,
  insurance,
  other,
}

extension ServiceTypeX on ServiceType {
  String get label => switch (this) {
        ServiceType.routine => 'טיפול תקופתי',
        ServiceType.repair => 'תיקון',
        ServiceType.tires => 'צמיגים',
        ServiceType.brakes => 'בלמים',
        ServiceType.timingBelt => 'רצועת תזמון',
        ServiceType.test => 'טסט',
        ServiceType.insurance => 'ביטוח',
        ServiceType.other => 'אחר',
      };
}

/// One entry in a vehicle's service history.
///
/// **Append-only, and that is the entire feature.** A record cannot be edited
/// and cannot be deleted — not by the owner, not by anyone. It is enforced in
/// three places on purpose: the security rules refuse `update` and `delete`,
/// [ServiceRepository] exposes no method that could attempt either, and the UI
/// offers no button for it. A log its owner can quietly rewrite is worth
/// nothing to the next buyer, so the immutability *is* the product.
///
/// A mistake is fixed by adding a correction record pointing at the original
/// through [correctsServiceId]. The wrong entry stays visible. That is the
/// honest behaviour: the reader sees that something was corrected, and when.
class ServiceRecord {
  final String id;
  final ServiceType type;
  final String title; // "טיפול 60,000"
  final DateTime date;
  final int km;
  final int cost; // shekels
  final String? garageName;
  final String? notes;
  /// Whether a receipt image is stored for this record.
  ///
  /// **A flag, not a link.** It used to be `receiptUrl`, a tokenised Cloud
  /// Storage URL written into a document that is world-readable while the car
  /// is listed — so the invoice behind it was public, and closing the listing
  /// did not take it back. The bytes now live in a `file` subcollection the
  /// rules keep to the owner, and this says only that there is something to
  /// open.
  final bool hasReceipt;

  /// Whether a buyer may see the receipt — a redacted copy of it, never the
  /// original.
  ///
  /// **Off until the owner turns it on, per receipt**, the same contract the
  /// passport's documents keep. Turning it on stores a second image, the one
  /// the owner painted over in the redaction screen, at `file/shared`; the
  /// rules let a signed-in buyer read that one file and only while the car
  /// is listed. The original at `file/blob` stays the owner's alone. Turning
  /// it off deletes the shared copy, so it genuinely revokes.
  final bool receiptShared;

  /// Who entered it. Kept across ownership transfer so a buyer can tell which
  /// records came from which owner, and so a past owner keeps read access to
  /// what they themselves wrote.
  final String addedByOwnerId;

  final DateTime createdAt;

  /// Set when this record corrects an earlier one.
  final String? correctsServiceId;

  /// The garage in the places directory, when the owner picked one from the
  /// suggestions rather than typing a name freehand.
  ///
  /// Null is the ordinary case and always will be: most people type. A record
  /// without it is a complete record — this only decides whether the garage's
  /// name is a link to its page.
  ///
  /// **The garage's rating is deliberately NOT stored here.** Denormalising it
  /// at save time would freeze a number that moves: a service logged in 2024
  /// would show that garage's 2024 rating forever. The timeline reads the
  /// places it needs in one batch instead — a handful of documents per screen,
  /// always current.
  final String? placeId;

  /// When the owner last changed this record, or null if they never have.
  ///
  /// Records became editable on David's instruction, because typos happen and
  /// the correction flow was more machinery than the problem needed. This
  /// field is the price of that: a buyer reading the history is told which
  /// entries were changed after the fact, and when. An editable log that does
  /// not say so is a log that quietly rewrote itself.
  final DateTime? editedAt;

  const ServiceRecord({
    required this.id,
    required this.type,
    required this.title,
    required this.date,
    required this.km,
    this.cost = 0,
    this.garageName,
    this.notes,
    this.hasReceipt = false,
    this.receiptShared = false,
    required this.addedByOwnerId,
    required this.createdAt,
    this.correctsServiceId,
    this.editedAt,
    this.placeId,
  });

  bool get isCorrection => correctsServiceId != null;

  bool get wasEdited => editedAt != null;

  /// What a buyer can open: there is a receipt, and its owner chose to show
  /// the redacted copy. A flag without the image behind it shows nothing.
  bool get buyerCanSeeReceipt => hasReceipt && receiptShared;

  /// The same record with the caller's changes and a fresh edit stamp. The
  /// three fields it refuses to take are the ones that decide whose record
  /// this is and when it entered the history.
  ServiceRecord edited({
    required ServiceType type,
    required String title,
    required DateTime date,
    required int km,
    required int cost,
    String? garageName,
    /// Passed rather than carried over: an edit that changes the garage name
    /// has to be able to drop the link, or the record would point at the page
    /// of a garage it no longer names.
    String? placeId,
    String? notes,
    required DateTime at,
  }) =>
      ServiceRecord(
        id: id,
        type: type,
        title: title,
        date: date,
        km: km,
        cost: cost,
        garageName: garageName,
        placeId: placeId,
        notes: notes,
        hasReceipt: hasReceipt,
        receiptShared: receiptShared,
        addedByOwnerId: addedByOwnerId,
        createdAt: createdAt,
        correctsServiceId: correctsServiceId,
        editedAt: at,
      );

  factory ServiceRecord.fromFirestore(Map<String, dynamic> data, String id) {
    return ServiceRecord(
      id: id,
      type: ServiceType.values.firstWhere(
        (t) => t.name == data['type'],
        orElse: () => ServiceType.other,
      ),
      title: data['title'] ?? '',
      date: (data['date'] as dynamic)?.toDate() ?? DateTime.now(),
      km: (data['km'] ?? 0) is int
          ? (data['km'] ?? 0)
          : int.tryParse('${data['km']}') ?? 0,
      cost: (data['cost'] ?? 0) is int
          ? (data['cost'] ?? 0)
          : int.tryParse('${data['cost']}') ?? 0,
      garageName: data['garageName'],
      notes: data['notes'],
      hasReceipt: data['hasReceipt'] == true,
      receiptShared: data['receiptShared'] == true,
      addedByOwnerId: data['addedByOwnerId'] ?? '',
      createdAt: (data['createdAt'] as dynamic)?.toDate() ?? DateTime.now(),
      correctsServiceId: data['correctsServiceId'],
      editedAt: (data['editedAt'] as dynamic)?.toDate(),
      placeId: data['placeId'],
    );
  }

  Map<String, dynamic> toFirestore() => {
        'type': type.name,
        'title': title,
        'date': date,
        'km': km,
        'cost': cost,
        'garageName': garageName,
        'notes': notes,
        'hasReceipt': hasReceipt,
        'addedByOwnerId': addedByOwnerId,
        'createdAt': createdAt,
        'correctsServiceId': correctsServiceId,
        // Only when it has been edited. A key present on every record would
        // make "was this changed?" a question about null rather than about
        // presence, and the security rule reads the same field.
        if (editedAt != null) 'editedAt': editedAt,
        if (placeId != null) 'placeId': placeId,
        // Only when on. Off is the absence of the key, as on every record
        // written before sharing existed.
        if (receiptShared) 'receiptShared': true,
      };
}
