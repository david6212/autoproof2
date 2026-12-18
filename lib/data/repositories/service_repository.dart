import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/utils/service_odometer.dart';
import '../models/service_record.dart';
import 'dart:typed_data';

import '../../core/utils/document_redactor.dart';

/// The service history of a vehicle: add and edit, never delete.
///
/// **This class was append-only until 25/08/2026**, and the comment here used
/// to say no edit method would ever exist. David asked for one — typos happen,
/// and the correction flow (a second record pointing at the first) was more
/// machinery than the problem needed. [updateService] is that method.
///
/// Three things hold the feature together in its place:
/// - **An edit stamps itself.** `editedAt` is set on every update and shown to
///   buyers, so an entry that changed after the fact says so.
/// - **An edit cannot change whose record it is**, or when it entered the
///   history. The security rule pins `addedByOwnerId` and `createdAt`.
/// - **[deleteService] still does not exist, and should not.** Fixing a wrong
///   figure and erasing an inconvenient service are different acts, and only
///   the first leaves something that is still a history. The rules refuse
///   deletion outright, so such a method could only fail at runtime.
///
/// `correctsServiceId` is kept: records written before editing existed carry
/// it, and dropping the field would orphan them.
class ServiceRepository {
  ServiceRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _vehicle(String vehicleId) =>
      _db.collection('vehicles').doc(vehicleId);

  CollectionReference<Map<String, dynamic>> _services(String vehicleId) =>
      _vehicle(vehicleId).collection('services');

  /// The single document holding one receipt's bytes.
  ///
  /// A fixed id, one level below the record, for the same two reasons the
  /// passport's documents use: listing the timeline must not download every
  /// invoice in it, and the rules can then keep the file to the owner while
  /// the record above it stays readable to a buyer.
  DocumentReference<Map<String, dynamic>> _receipt(
          String vehicleId, String serviceId) =>
      _services(vehicleId).doc(serviceId).collection('file').doc('blob');

  /// Stores a receipt image for a record, and marks the record as having one.
  ///
  /// The bytes are resized and re-encoded by [DocumentRedactor] first — the
  /// same path a licence scan takes — because a Firestore document is capped
  /// at 1 MiB and a photo of a printed invoice is usually larger. Nothing is
  /// truncated: a file that cannot be made to fit is refused.
  Future<void> setReceipt({
    required String vehicleId,
    required String serviceId,
    required Uint8List bytes,
  }) async {
    final prepared = DocumentRedactor.prepare(bytes, const []);
    if (prepared == null) {
      throw ArgumentError('לא הצלחנו לשמור את הקבלה');
    }

    // ONE batch. As two writes, a refused flag left the image stored with
    // nothing pointing at it — invisible to the owner, and the very file
    // account deletion then failed to reach (SEC-30, SEC-17).
    final batch = _db.batch();
    batch.set(_receipt(vehicleId, serviceId), {
      'bytes': Blob(prepared.bytes),
      'width': prepared.width,
      'height': prepared.height,
    });
    batch.update(_services(vehicleId).doc(serviceId), {'hasReceipt': true});
    await batch.commit();
  }

  /// The redacted copy a buyer is allowed to read, beside the original.
  DocumentReference<Map<String, dynamic>> _sharedReceipt(
          String vehicleId, String serviceId) =>
      _services(vehicleId).doc(serviceId).collection('file').doc('shared');

  /// Shows a receipt to buyers: stores the copy the owner redacted and turns
  /// the record's switch on, in one batch.
  ///
  /// [redacted] must come out of the redaction screen — it is the only thing
  /// that ever lands at `file/shared`, and the rules give buyers that path
  /// and no other. The original is not touched.
  Future<void> shareReceipt({
    required String vehicleId,
    required String serviceId,
    required RedactedDocument redacted,
  }) async {
    final batch = _db.batch();
    batch.set(_sharedReceipt(vehicleId, serviceId), {
      'bytes': Blob(redacted.bytes),
      'width': redacted.width,
      'height': redacted.height,
      'boxCount': redacted.boxCount,
    });
    batch.update(
        _services(vehicleId).doc(serviceId), {'receiptShared': true});
    await batch.commit();
  }

  /// Hides it again. The shared copy is deleted, not just flagged, so a
  /// buyer who still has the listing open loses it on the next read.
  Future<void> unshareReceipt({
    required String vehicleId,
    required String serviceId,
  }) async {
    final batch = _db.batch();
    batch.update(
        _services(vehicleId).doc(serviceId), {'receiptShared': false});
    batch.delete(_sharedReceipt(vehicleId, serviceId));
    await batch.commit();
  }

  /// The redacted copy, for a buyer who opens it.
  Future<Uint8List?> sharedReceiptBytes(
      String vehicleId, String serviceId) async {
    final snap = await _sharedReceipt(vehicleId, serviceId).get();
    final blob = snap.data()?['bytes'];
    return blob is Blob ? blob.bytes : null;
  }

  /// The receipt itself, fetched only when the owner opens it.
  Future<Uint8List?> receiptBytes(String vehicleId, String serviceId) async {
    final snap = await _receipt(vehicleId, serviceId).get();
    final blob = snap.data()?['bytes'];
    return blob is Blob ? blob.bytes : null;
  }

  /// The timeline, newest first.
  Stream<List<ServiceRecord>> watchServices(String vehicleId) =>
      _services(vehicleId).snapshots().map((snap) {
        final list = [
          for (final d in snap.docs) ServiceRecord.fromFirestore(d.data(), d.id),
        ];
        // Client-side so no composite index is needed, and so the order is the
        // same for the owner and for a buyer reading the published history.
        list.sort((a, b) => b.date.compareTo(a.date));
        return list;
      });

  /// One read, for the buyer-facing history on a listing.
  Future<List<ServiceRecord>> getServices(String vehicleId) async {
    final snap = await _services(vehicleId).get();
    final list = [
      for (final d in snap.docs) ServiceRecord.fromFirestore(d.data(), d.id),
    ];
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  /// Saves the owner's changes to a record they already entered.
  ///
  /// Deliberately NOT gated on the odometer rule that [addService] enforces.
  /// The commonest edit is exactly the one that has to go down — fixing a
  /// typed 168,400 to 68,400 — and refusing it would leave the wrong figure
  /// in place.
  ///
  /// Which is why the vehicle's `currentKm` is recomputed here from every
  /// record rather than left alone, but only when this record is the one that
  /// set it. A refuel or the owner can have put a higher reading on the car,
  /// and fixing a typo in an old service used to drop the car back to its last
  /// service, taking the reminders with it.
  Future<void> updateService(String vehicleId, ServiceRecord record) async {
    // The two fields the rule pins are removed rather than rewritten with
    // the same values. A Firestore timestamp carries nanoseconds and a Dart
    // DateTime only microseconds, so a `createdAt` that has been read into the
    // model and written back is not always byte-identical to the one stored —
    // and the rule compares them exactly. `update` writes only the keys it is
    // given, so leaving them out leaves them untouched.
    final fields = record.toFirestore()
      ..remove('createdAt')
      ..remove('addedByOwnerId');

    final batch = _db.batch();
    batch.update(_services(vehicleId).doc(record.id), fields);

    final others = await _services(vehicleId).get();
    var highest = record.km;
    var before = 0;
    for (final d in others.docs) {
      final km = ServiceRecord.fromFirestore(d.data(), d.id).km;
      if (d.id == record.id) {
        before = km;
      } else if (km > highest) {
        highest = km;
      }
    }
    final shown = (await _vehicle(vehicleId).get()).data()?['currentKm'];
    if (shown is int && shown > before && shown > highest) highest = shown;
    batch.update(_vehicle(vehicleId), {'currentKm': highest});

    await batch.commit();
  }

  /// An id reserved before the record is written, so a receipt can be uploaded
  /// to a path that already names the record it belongs to.
  String newServiceId(String vehicleId) => _services(vehicleId).doc().id;

  /// Adds a record and advances the vehicle's denormalised counters in the
  /// same batch, so the count and the timeline can never disagree.
  ///
  /// The odometer rule is checked here rather than only in the form because it
  /// is what makes the history readable in order: see [ServiceOdometer].
  /// Corrections are exempt — fixing a typo of 168,400 to 68,400 has to be
  /// able to go down.
  Future<void> addService(
    String vehicleId,
    ServiceRecord record,
  ) async {
    final snap = await _vehicle(vehicleId).get();
    final data = snap.data();
    if (data == null) {
      throw StateError('הרכב לא נמצא');
    }

    final currentKm = (data['currentKm'] ?? 0) is int
        ? data['currentKm'] as int
        : int.tryParse('${data['currentKm']}') ?? 0;
    final serviceCount = (data['serviceCount'] ?? 0) is int
        ? data['serviceCount'] as int
        : int.tryParse('${data['serviceCount']}') ?? 0;

    if (!record.isCorrection) {
      final conflict = ServiceOdometer.conflict(
        records: await getServices(vehicleId),
        date: record.date,
        km: record.km,
        currentKm: currentKm,
      );
      if (conflict != null) throw ArgumentError(conflict);
    }

    final serviceRef = record.id.isEmpty
        ? _services(vehicleId).doc()
        : _services(vehicleId).doc(record.id);
    final batch = _db.batch();
    batch.set(serviceRef, record.toFirestore());

    // The rules let the count rise only beside the record that earns it, so
    // the update names that record. `lastServiceAt` is written only when it
    // actually advances: re-writing the old value would round-trip it through
    // a Dart DateTime, and the rule compares timestamps exactly.
    final lastServiceAt = data['lastServiceAt'] as dynamic;
    final advancesLast =
        lastServiceAt == null || record.date.isAfter(lastServiceAt.toDate());
    // An old invoice typed in today starts the history where it really
    // started. The rule takes this date and no other.
    final firstServiceAt =
        (data['firstServiceAt'] as dynamic)?.toDate() as DateTime?;
    final startsHistory = serviceCount == 0 ||
        firstServiceAt == null ||
        record.date.isBefore(firstServiceAt);
    final vehicleUpdate = <String, dynamic>{
      'serviceCount': FieldValue.increment(1),
      'lastServiceId': serviceRef.id,
      if (advancesLast) 'lastServiceAt': record.date,
      if (startsHistory) 'firstServiceAt': record.date,
      // A correction does not advance the odometer: it exists precisely
      // because the earlier reading was wrong.
      if (!record.isCorrection) 'currentKm': math.max(currentKm, record.km),
    };
    batch.update(_vehicle(vehicleId), vehicleUpdate);

    // A listing that is on the market right now must show the history as it
    // stands, so its denormalised copy moves with the record.
    //
    // This looks like it contradicts the rule that badge fields are frozen at
    // publish time, and it does not: freezing protects listings the passport
    // is no longer attached to, so logging a service years later cannot change
    // what an old advert claimed. While `activeCarId` points here, the advert
    // and the history are the same car being sold today.
    final activeCarId = data['activeCarId'];
    if (data['isListed'] == true && activeCarId is String) {
      final count = serviceCount + 1;
      final first = startsHistory ? record.date : firstServiceAt;
      final last = _laterOf(data['lastServiceAt'], record.date);
      batch.update(_db.collection('cars').doc(activeCarId), {
        'vehicleId': vehicleId,
        'serviceCount': count,
        'historySpanMonths': last.difference(first).inDays ~/ 30,
        'hasDocumentedHistory':
            count >= 3 && last.difference(first).inDays ~/ 30 >= 6,
      });
    }

    await batch.commit();
  }

  static DateTime _laterOf(dynamic existing, DateTime candidate) {
    final current = (existing as dynamic)?.toDate() as DateTime?;
    if (current == null) return candidate;
    return candidate.isAfter(current) ? candidate : current;
  }
}
