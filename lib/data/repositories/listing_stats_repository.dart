import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/chat_model.dart';

/// Two numbers for the seller: how many devices opened the listing, and how
/// many people wrote about it.
///
/// The view side is a bare counter at `cars/{id}/stats/views`. It holds no
/// uid, no device id and no time, so there is nothing in it that says WHO
/// looked — not to the seller, and not to us. `firestore.rules` lets it move
/// only by one and lets only the seller read it.
class ListingStatsRepository {
  ListingStatsRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _views(String carId) =>
      _db.collection('cars').doc(carId).collection('stats').doc('views');

  Future<void> addView(String carId) => _views(carId)
      .set({'count': FieldValue.increment(1)}, SetOptions(merge: true));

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
