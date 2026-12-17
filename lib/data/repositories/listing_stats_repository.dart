import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/chat_model.dart';

/// Two numbers for the seller: how many accounts opened the listing, and how
/// many people wrote about it.
///
/// A view is two documents written together: `viewers/{uid}`, which says this
/// account has been counted, and `stats/views`, the number. `firestore.rules`
/// refuses either without the other, so one account is one view no matter what
/// a client sends. The seller can read the number and not the markers.
class ListingStatsRepository {
  ListingStatsRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _views(String carId) =>
      _db.collection('cars').doc(carId).collection('stats').doc('views');

  DocumentReference<Map<String, dynamic>> _viewer(String carId, String uid) =>
      _db.collection('cars').doc(carId).collection('viewers').doc(uid);

  /// Counts [uid] as a viewer, once for good. A repeat does nothing.
  Future<void> addView({required String carId, required String uid}) async {
    final marker = _viewer(carId, uid);
    if ((await marker.get()).exists) return;
    final batch = _db.batch()
      ..set(marker, {'uid': uid})
      ..set(_views(carId), {'count': FieldValue.increment(1)},
          SetOptions(merge: true));
    await batch.commit();
  }

  /// No document means nobody was counted yet, which is zero.
  Stream<int> streamViews(String carId) => _views(carId)
      .snapshots()
      .map((d) => (d.data()?['count'] as num?)?.toInt() ?? 0);

  /// Conversations about this listing that hold at least one message.
  ///
  /// Not the length of the seller's chat list, which is wrong both ways: a
  /// chat document is created when a buyer OPENS the chat, before writing
  /// anything, and a conversation the seller hid from the list still happened.
  /// One chat exists per buyer per listing, so this counts people.
  Stream<int> streamMessagers({
    required String carId,
    required String sellerId,
  }) =>
      _db
          .collection('chats')
          .where('participants', arrayContains: sellerId)
          .snapshots()
          .map((s) => s.docs
              .map((d) => ChatModel.fromFirestore(d.data(), d.id))
              .where((c) =>
                  c.carId == carId &&
                  c.sellerId == sellerId &&
                  c.lastMessageAt != null)
              .length);
}
