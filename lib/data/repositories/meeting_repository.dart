import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/car_meeting.dart';
import '../models/chat_model.dart';

/// Meetings agreed in the chat, and the public number of them.
///
/// The meeting is `cars/{car}/meetings/{buyer}`, which only the two people
/// read. The number is `cars/{car}/stats/meetings`, which anybody may read
/// and which says how many and never who. The rules refuse either without the
/// other.
class MeetingRepository {
  MeetingRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _car(String carId) =>
      _db.collection('cars').doc(carId);

  DocumentReference<Map<String, dynamic>> _meeting(ChatModel chat) =>
      _car(chat.carId).collection('meetings').doc(chat.buyerId);

  DocumentReference<Map<String, dynamic>> _count(String carId) =>
      _car(carId).collection('stats').doc('meetings');

  Stream<CarMeeting?> stream(ChatModel chat) => _meeting(chat)
      .snapshots()
      .map((d) => CarMeeting.fromFirestore(d.data()));

  /// No document means nobody agreed on one yet.
  Stream<int> streamCount(String carId) => _count(carId)
      .snapshots()
      .map((d) => (d.data()?['count'] as num?)?.toInt() ?? 0);

  /// Proposes [at], in place of a proposal nobody agreed to or a meeting that
  /// was called off.
  Future<void> propose({
    required ChatModel chat,
    required String uid,
    required DateTime at,
  }) =>
      _meeting(chat).set({
        'at': Timestamp.fromDate(at),
        'status': MeetingStatus.proposed.name,
        'proposedBy': uid,
        'by': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> agree({
    required ChatModel chat,
    required String uid,
    required CarMeeting meeting,
  }) =>
      _move(chat, uid, meeting, MeetingStatus.agreed, 1);

  /// Turns down a proposal, or calls off what was agreed. Only the second was
  /// counted, so only the second is taken back out.
  Future<void> cancel({
    required ChatModel chat,
    required String uid,
    required CarMeeting meeting,
  }) =>
      _move(chat, uid, meeting, MeetingStatus.cancelled,
          meeting.status == MeetingStatus.agreed ? -1 : 0);

  Future<void> _move(ChatModel chat, String uid, CarMeeting meeting,
      MeetingStatus to, int step) {
    final batch = _db.batch()
      ..update(_meeting(chat), {
        // The time this person was looking at. If the other side moved it a
        // second ago, the rules refuse rather than agree to a time unseen.
        'at': Timestamp.fromDate(meeting.at),
        'status': to.name,
        'by': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    if (step != 0) {
      batch.set(_count(chat.carId), {'count': FieldValue.increment(step)},
          SetOptions(merge: true));
      // The number is public and cannot say whose meeting moved it, so a
      // seller names the buyer where only the seller reads.
      if (uid == chat.sellerId) {
        batch.set(_car(chat.carId).collection('private').doc('lastMeeting'),
            {'buyerId': chat.buyerId});
      }
    }
    return batch.commit();
  }
}
