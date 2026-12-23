import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/car_model.dart';
import '../models/car_note_model.dart';
import '../models/plate_snapshot_model.dart';
import 'operator_inbox_repository.dart';

/// All reads/writes for the cars collection and per-user saved cars.
class CarRepository {
  CarRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _cars => _db.collection('cars');

  CollectionReference<Map<String, dynamic>> _saved(String uid) =>
      _db.collection('users').doc(uid).collection('saved');

  /// How long a listing stays visible. Past this it is treated as expired and
  /// withheld everywhere, so stale personal data stops circulating.
  ///
  /// NOTE: this hides expired listings, it does not erase them. Scheduled
  /// deletion needs a server-side job (Cloud Functions / a scheduled task),
  /// which the current Firebase plan does not include — see [expiredBefore].
  static const retention = Duration(days: 730); // 24 months

  /// Cut-off date: anything created before this is expired.
  static DateTime get expiredBefore => DateTime.now().subtract(retention);

  /// Whether a listing is still inside the 24-month window.
  ///
  /// **One decision, three read paths.** The cutoff used to live inline in
  /// `streamActiveCars` alone, so the list hid an expired listing while a
  /// direct `/car/:id` link and the saved list both still opened it — with its
  /// photos, its description and its seller's uid, for anyone who kept the
  /// URL. "מוסתרות מהשירות" is not what a shared link was doing.
  ///
  /// The boundary day counts as expired, matching what `streamActiveCars`
  /// already did, so the paths cannot drift apart by a day.
  ///
  /// [cutoff] lets a caller filter a whole batch against one instant rather
  /// than re-reading the clock per listing.
  static bool withinRetention(DateTime createdAt, [DateTime? cutoff]) =>
      createdAt.isAfter(cutoff ?? expiredBefore);

  /// How far inside [retention] the feed query reaches. The rules refuse any
  /// listing older than 730 days by THEIR clock, and a query whose results
  /// they cannot prove readable is refused whole — so the feed asks for a
  /// window a few days narrower, and a phone clock that is a day or two
  /// behind cannot take the whole feed down with it (SEC-25).
  static const feedQueryRetention = Duration(days: 725);

  /// Stream of active listings, newest first, excluding expired ones.
  Stream<List<CarModel>> streamActiveCars() {
    // The `createdAt` bound is what lets the rules admit this query, and it
    // is why `firestore.indexes.json` carries a (status, createdAt) index.
    // Sorted client-side all the same, newest first.
    return _cars
        .where('status', isEqualTo: CarStatus.active.name)
        .where('createdAt',
            isGreaterThan: Timestamp.fromDate(
                DateTime.now().subtract(feedQueryRetention)))
        .snapshots()
        .map((snap) {
      final cutoff = expiredBefore;
      final cars = snap.docs
          .map((d) => CarModel.fromFirestore(d.data(), d.id))
          .where((c) => withinRetention(c.createdAt, cutoff))
          .toList();
      cars.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return cars;
    });
  }

  /// Ids of listings past the retention window, for a future purge job to
  /// delete. Nothing calls this yet. Since SEC-25 the rules refuse this query
  /// to every client — an expired listing is readable only by its seller — so
  /// the purge it was written for has to run on a server, with admin rights.
  Future<List<String>> expiredListingIds() async {
    final snap = await _cars
        .where('createdAt', isLessThan: Timestamp.fromDate(expiredBefore))
        .get();
    return [for (final d in snap.docs) d.id];
  }

  /// One listing, or null when there is nothing to show.
  ///
  /// Null also for an expired one: this is the path a shared `/car/:id` link
  /// takes, and the saved list fetches through it too, so the retention
  /// promise is kept here rather than only in the browse list. The router
  /// already renders null as "this page does not exist".
  Future<CarModel?> getCarById(String id) async {
    final DocumentSnapshot<Map<String, dynamic>> snap;
    try {
      snap = await _cars.doc(id).get();
    } on FirebaseException catch (e) {
      // An expired listing is refused by the rules now (SEC-25), not just
      // filtered here. To the reader it is the same thing: not available.
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
    if (!snap.exists || snap.data() == null) return null;
    return visibleCar(snap.data()!, snap.id);
  }

  /// The listing as a reader may see it, or null when they may not.
  ///
  /// Split out of [getCarById] so the retention decision can be run against a
  /// real document without a Firestore: the classes a fake would have to
  /// implement are sealed, and the alternative was to test this by reading
  /// the source, which is how SEC-05 stayed hidden.
  static CarModel? visibleCar(Map<String, dynamic> data, String id) {
    final car = CarModel.fromFirestore(data, id);
    return withinRetention(car.createdAt) ? car : null;
  }

  /// RULE 2 — a seller may have at most one active listing.
  Future<bool> hasActiveListing(String sellerId) async {
    final q = await _cars
        .where('sellerId', isEqualTo: sellerId)
        .where('status', isEqualTo: CarStatus.active.name)
        .limit(1)
        .get();
    return q.docs.isNotEmpty;
  }

  /// Creates a listing and returns its new id.
  /// Creates a listing, keeping the plate out of the public document.
  ///
  /// Two writes rather than one: the listing everyone can read, and a private
  /// subdocument only the seller can. The plate is what turns a car into a
  /// named person at the registry, so it lives in the second.
  Future<String> createListing(CarModel car) async {
    final ref = await _cars.add(car.toFirestore());
    await _writePrivatePlate(ref.id, car.plate);
    return ref.id;
  }

  /// `cars/{id}/private/registry` — see `firestore.rules`. Best-effort by
  /// design: a listing that exists without it is a listing whose owner cannot
  /// refresh the registry data, which is recoverable. A listing that fails to
  /// publish because of it is not.
  Future<void> _writePrivatePlate(String carId, String plate) async {
    if (plate.isEmpty) return;
    try {
      await _cars.doc(carId).collection('private').doc('registry').set({
        'plate': plate,
      });
    } catch (_) {
      // Swallowed deliberately; see above.
    }
  }

  /// The plate behind a listing, for the seller who owns it.
  ///
  /// Returns empty for anyone else — the rules refuse the read, and that is
  /// the point rather than an error to report.
  Future<String> plateFor(String carId) async {
    try {
      final doc =
          await _cars.doc(carId).collection('private').doc('registry').get();
      return '${doc.data()?['plate'] ?? ''}';
    } catch (_) {
      return '';
    }
  }

  /// Publishes a listing straight from a vehicle passport, linking the two in
  /// one atomic write.
  ///
  /// A batch rather than two writes because the halves are only correct
  /// together: a car pointing at a vehicle that does not know it is listed
  /// would leave the buyer's service history unreadable (the rules open it on
  /// the vehicle's `isListed`), and a vehicle marked listed with no car would
  /// leave a passport that cannot be published again.
  Future<String> publishFromVehicle({
    required CarModel car,
    required String vehicleId,
  }) async {
    final carRef = _cars.doc();
    final vehicleRef = _db.collection('vehicles').doc(vehicleId);

    final batch = _db.batch();
    batch.set(carRef, car.toFirestore());
    batch.update(vehicleRef, {
      'isListed': true,
      'activeCarId': carRef.id,
    });
    await batch.commit();
    await _writePrivatePlate(carRef.id, car.plate);
    return carRef.id;
  }

  /// Takes a listing down and releases its passport, so the car can be listed
  /// again later without the vehicle being stuck as "listed".
  Future<void> closeListing({
    required String carId,
    required CarStatus status,
    String? vehicleId,
  }) async {
    final batch = _db.batch();
    batch.update(_cars.doc(carId), {'status': status.name});
    if (vehicleId != null) {
      batch.update(_db.collection('vehicles').doc(vehicleId), {
        'isListed': false,
        'activeCarId': null,
      });
    }
    await batch.commit();
  }

  /// Takes the seller's own listing down, along with whatever passport still
  /// points at it.
  ///
  /// The passport is found from its side (`activeCarId`): a listing published
  /// the ordinary way and documented later does not carry a `vehicleId`.
  /// Changing the status alone left the passport "listed" for good — its
  /// service history readable by everyone, and the car impossible to publish
  /// again from the garage.
  Future<void> closeMyListing({
    required String ownerId,
    required String carId,
    required CarStatus status,
  }) async {
    // Filtered here, so no composite index is needed.
    final mine =
        await _db
            .collection('vehicles')
            .where('ownerId', isEqualTo: ownerId)
            .get();
    final batch = _db.batch();
    batch.update(_cars.doc(carId), {'status': status.name});
    for (final d in mine.docs) {
      if (d.data()['activeCarId'] == carId) {
        batch.update(d.reference, {'isListed': false, 'activeCarId': null});
      }
    }
    await batch.commit();
  }

  /// The parts of a listing that are the seller's word. Anything else — the
  /// registry's answer, the history claims, the dates — has its own way in.
  static const editableFields = {
    'price',
    'km',
    'area',
    'hand',
    'handStated',
    'description',
    'reasonForSelling',
  };

  Future<void> updateDetails(String carId, Map<String, Object> changes) {
    final other = changes.keys.toSet().difference(editableFields);
    if (other.isNotEmpty) throw ArgumentError('not editable: $other');
    return _cars.doc(carId).update(changes);
  }

  /// Replaces the registry answer stored on a listing, and stamps the time.
  ///
  /// Only the seller can call this in practice: it needs the plate, which is
  /// theirs. The date is written in the same operation because a snapshot
  /// without one is indistinguishable from a fresh answer.
  Future<void> refreshGovSnapshot(
    String carId,
    Map<String, dynamic> snapshot,
  ) {
    return _cars.doc(carId).update({
      'govSnapshot': snapshot,
      // The server's clock, not the phone's: the rules accept a new snapshot
      // only beside a date equal to the time of the write (SEC-21).
      'govCheckedAt': FieldValue.serverTimestamp(),
    });
  }

  /// The seller states how many owners the car has had.
  Future<void> setHand(String carId, int hand) {
    return _cars.doc(carId).update({'hand': hand, 'handStated': true});
  }

  Future<void> updatePhotos(String carId, List<String> photos) {
    return _cars.doc(carId).update({'photos': photos});
  }

  /// Records a buyer's "like" on a car and returns whether it's a mutual match.
  /// A match occurs when the seller has already liked this buyer, or when the
  /// car is flagged `demoMatch: true` (used to demo the flow without Cloud
  /// Functions on the free plan).
  Future<bool> likeCar(String carId, String buyerId) async {
    await _cars
        .doc(carId)
        .collection('buyer_likes')
        .doc(buyerId)
        // `uid` repeats the document id so that "delete my account" can find
        // this like on somebody else's listing with a collection-group query.
        .set({'likedAt': FieldValue.serverTimestamp(), 'uid': buyerId});

    final carSnap = await _cars.doc(carId).get();
    final demoMatch = carSnap.data()?['demoMatch'] == true;

    final sellerLike = await _cars
        .doc(carId)
        .collection('seller_likes')
        .doc(buyerId)
        .get();

    return demoMatch || sellerLike.exists;
  }

  // ---- Visitor notes (public, per listing) ----

  CollectionReference<Map<String, dynamic>> _notes(String carId) =>
      _cars.doc(carId).collection('notes');

  /// Stream of visitor notes for a car, newest first.
  Stream<List<CarNote>> streamNotes(String carId) {
    return _notes(carId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CarNote.fromFirestore(d.data(), d.id))
            .toList());
  }

  Future<void> addNote({
    required String carId,
    required String authorUid,
    required String authorName,
    required List<NoteTag> tags,
  }) {
    return _notes(carId).add(CarNote(
      id: '',
      authorUid: authorUid,
      authorName: authorName,
      createdAt: DateTime.now(),
      tags: tags,
    ).toFirestore());
  }

  /// Deletes a note. Security rules ensure only its author can.
  Future<void> deleteNote(String carId, String noteId) {
    return _notes(carId).doc(noteId).delete();
  }

  /// Flags a note for admin review (e.g. defamatory / off-topic content).
  ///
  /// Returns false when this person already has an unanswered report on this
  /// note, so the screen can say so rather than pretend a second was filed.
  Future<bool> reportNote({
    required String carId,
    required String noteId,
    required String reporterUid,
  }) {
    return fileOnce(
      _db.collection('note_reports').doc(reportId([carId, noteId], reporterUid)),
      {
        'carId': carId,
        'noteId': noteId,
        'reporterUid': reporterUid,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );
  }

  /// One channel for every "this is wrong" and "delete my data" request, so a
  /// user never has to hunt for how to challenge something.
  ///
  /// One open request per person, per kind, per listing — see [fileOnce].
  Future<bool> submitCorrection({
    required String kind,
    required String reporterUid,
    required String carId,
    String note = '',
  }) {
    return fileOnce(
      _db
          .collection('data_corrections')
          .doc(reportId([kind, carId], reporterUid)),
      {
        'kind': kind,
        'carId': carId,
        'reporterUid': reporterUid,
        'note': note,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );
  }

  // ---- Buyer journey progress (private, per buyer + car) ----

  DocumentReference<Map<String, dynamic>> _journey(String carId, String uid) =>
      _cars.doc(carId).collection('journeys').doc(uid);

  /// Stream of the buyer's current stage for a car. Defaults to 1 (the gov-data
  /// check counts as done, so the physical inspection is the first live step).
  Stream<int> streamJourneyStage(String carId, String uid) {
    return _journey(carId, uid).snapshots().map((snap) {
      final stage = snap.data()?['stage'];
      return stage is int ? stage : 1;
    });
  }

  Future<void> setJourneyStage(String carId, String uid, int stage) {
    return _journey(carId, uid).set({
      // See `likeCar`: the field is what account deletion queries on.
      'uid': uid,
      'stage': stage,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ---- Plate history (cross-listing memory, keyed by plate) ----

  CollectionReference<Map<String, dynamic>> _plateSnapshots(String plate) =>
      _db.collection('plate_history').doc(plate).collection('snapshots');

  /// Records a snapshot of a listing so the same plate, relisted later by
  /// anyone, can be cross-checked. Best-effort — never blocks publishing.
  Future<void> recordPlateSnapshot({
    required String plate,
    required String carId,
    required int km,
    required double price,
    required SellerType sellerType,
    required String area,
  }) {
    return _plateSnapshots(plate).add(PlateSnapshot(
      id: '',
      carId: carId,
      km: km,
      price: price,
      sellerType: sellerType,
      area: area,
      createdAt: DateTime.now(),
    ).toFirestore());
  }

  /// All past snapshots for a plate, newest first.
  Future<List<PlateSnapshot>> getPlateHistory(String plate) async {
    final snap = await _plateSnapshots(plate)
        .orderBy('createdAt', descending: true)
        .get();
    return snap.docs
        .map((d) => PlateSnapshot.fromFirestore(d.data(), d.id))
        .toList();
  }

  // ---- Saved cars ----

  Stream<Set<String>> streamSavedIds(String uid) {
    return _saved(uid)
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.id).toSet());
  }

  /// The saved list: listings that still open, newest save first, and the
  /// ids that no longer do (expired past retention, or deleted).
  ///
  /// Both halves come from ONE snapshot. Working out "missing" on the screen
  /// from two separate streams flashed a just-saved car as gone for the
  /// moment the id had arrived and its listing had not.
  Stream<SavedList> streamSavedList(String uid) {
    return _saved(uid).snapshots().asyncMap((snap) async {
      // Newest save first. Firestore hands the documents back in id order,
      // which to the reader is no order at all.
      final ids = savedNewestFirst({
        for (final d in snap.docs)
          d.id: (d.data()['savedAt'] as Timestamp?)?.toDate(),
      });
      if (ids.isEmpty) return const SavedList(cars: [], gone: []);
      final cars = await Future.wait(ids.map(getCarById));
      return SavedList(
        cars: cars.whereType<CarModel>().toList(),
        gone: [
          for (var i = 0; i < ids.length; i++)
            if (cars[i] == null) ids[i],
        ],
      );
    });
  }

  /// Saved ids, the most recently saved first. A save still on its way to
  /// the server has no `savedAt` yet; it is the newest by definition.
  static List<String> savedNewestFirst(Map<String, DateTime?> savedAt) {
    final far = DateTime(9999);
    final ids = savedAt.keys.toList();
    ids.sort((a, b) => (savedAt[b] ?? far).compareTo(savedAt[a] ?? far));
    return ids;
  }

  /// Unsaves several at once: what is left of listings that expired or were
  /// deleted, which the saved screen offers to clear in one tap.
  Future<void> forgetSaved(String uid, Iterable<String> carIds) async {
    final batch = _db.batch();
    for (final id in carIds) {
      batch.delete(_saved(uid).doc(id));
    }
    await batch.commit();
  }

  Future<void> toggleSaved(String uid, String carId, bool save) {
    final doc = _saved(uid).doc(carId);
    return save
        ? doc.set({'savedAt': FieldValue.serverTimestamp()})
        : doc.delete();
  }
}

/// What [CarRepository.streamSavedList] returns.
class SavedList {
  const SavedList({required this.cars, required this.gone});

  /// Listings that still open, sold and withdrawn ones included.
  final List<CarModel> cars;

  /// Saved ids whose listing no longer opens.
  final List<String> gone;
}
