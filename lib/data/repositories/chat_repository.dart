import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/car_model.dart';
import '../models/chat_model.dart';
import '../models/message_model.dart';
import 'operator_inbox_repository.dart';

/// Real-time chat backed by Firestore.
///
/// A chat is deterministically keyed by "{carId}_{buyerId}" so each buyer has
/// exactly one conversation per car, and both parties reference the same doc.
class ChatRepository {
  ChatRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _chats =>
      _db.collection('chats');

  CollectionReference<Map<String, dynamic>> _messages(String chatId) =>
      _chats.doc(chatId).collection('messages');

  static String chatIdFor(String carId, String buyerId) => '${carId}_$buyerId';

  /// Ensures a chat exists between the buyer and the car's seller.
  Future<ChatModel> ensureChat({
    required CarModel car,
    required String buyerId,
  }) async {
    final id = chatIdFor(car.id, buyerId);
    final ref = _chats.doc(id);
    final snap = await ref.get();
    if (snap.exists && snap.data() != null) {
      return ChatModel.fromFirestore(snap.data()!, id);
    }

    final chat = ChatModel(
      id: id,
      participants: [buyerId, car.sellerId],
      buyerId: buyerId,
      sellerId: car.sellerId,
      carId: car.id,
      carTitle: car.title,
      carPhoto: car.coverPhoto ?? '',
      lastMessage: '',
      lastMessageAt: null,
      createdAt: DateTime.now(),
    );
    await ref.set(chat.toFirestore());
    return chat;
  }

  Stream<ChatModel?> streamChat(String chatId) =>
      _chats.doc(chatId).snapshots().map((snap) {
        final data = snap.data();
        return data == null ? null : ChatModel.fromFirestore(data, chatId);
      });

  Stream<List<MessageModel>> streamMessages(String chatId) {
    return _messages(chatId)
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map((s) => s.docs
            .map((d) => MessageModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String text,
  }) async {
    final now = DateTime.now();
    // Together or not at all. Two writes could leave a message in the thread
    // that the list, and the other side's unread mark, never heard about.
    final batch = _db.batch();
    batch.set(
      _messages(chatId).doc(),
      MessageModel(id: '', senderId: senderId, text: text, createdAt: now)
          .toFirestore(),
    );
    batch.update(_chats.doc(chatId), {
      'lastMessage': text,
      'lastMessageAt': now,
      'lastSenderId': senderId,
      // Sending counts as reading: the sender must never see their own
      // message come back as an unread notification.
      'lastRead.$senderId': now,
    });
    await batch.commit();
  }

  /// Records that [uid] has seen everything in the chat. Best-effort — a
  /// failure here must never stop the conversation from opening.
  Future<void> markRead({required String chatId, required String uid}) async {
    try {
      await _chats.doc(chatId).update({'lastRead.$uid': DateTime.now()});
    } catch (_) {
      // Offline, or a chat the user can no longer access. Nothing to do.
    }
  }

  /// Hides a chat from one person's list. **Not a delete.**
  ///
  /// The other participant keeps their copy: a conversation is a record of
  /// something two people did, and removing your own clutter is not grounds
  /// for reaching into someone else's history. A later message un-hides it,
  /// which is what people expect — hiding tidies a finished conversation, it
  /// does not block anyone. [block] does.
  Future<void> hideChat({required String chatId, required String uid}) {
    return _chats.doc(chatId).update({'hiddenAt.$uid': DateTime.now()});
  }

  CollectionReference<Map<String, dynamic>> _blocked(String uid) =>
      _db.collection('users').doc(uid).collection('blocked');

  /// Blocks the other side of [chat], across every car the two talk about.
  ///
  /// The rules do the refusing (`isBlockedPair`), in both directions, so it
  /// holds against an old version of the app as well as this one.
  Future<void> block({required String uid, required ChatModel chat}) {
    final title = chat.carTitle;
    return _blocked(uid).doc(chat.otherParticipant(uid)).set({
      'chatId': chat.id,
      'carTitle': title.length > 200 ? title.substring(0, 200) : title,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unblock({required String uid, required String otherUid}) =>
      _blocked(uid).doc(otherUid).delete();

  Stream<List<BlockedPerson>> streamBlocked(String uid) =>
      _blocked(uid).snapshots().map((s) => [
            for (final d in s.docs)
              BlockedPerson(
                uid: d.id,
                chatId: d.data()['chatId'] as String? ?? '',
                carTitle: d.data()['carTitle'] as String? ?? '',
              ),
          ]);

  /// Reports the other side of [chat] to the operator. The messages are not
  /// copied. False when this person's earlier report is still open.
  Future<bool> report({
    required String uid,
    required ChatModel chat,
    required String note,
  }) {
    final other = chat.otherParticipant(uid);
    return fileOnce(
      _db.collection('chat_reports').doc(reportId([chat.id, other], uid)),
      {
        'chatId': chat.id,
        'reportedUid': other,
        'reporterUid': uid,
        'note': note,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );
  }

  /// Puts a hidden chat back in [uid]'s list.
  Future<void> unhideChat({required String chatId, required String uid}) {
    return _chats.doc(chatId).update({'hiddenAt.$uid': FieldValue.delete()});
  }

  /// Records that [uid]'s device has pulled this chat down — the second tick.
  ///
  /// Written from the chat LIST rather than the chat screen, because delivery
  /// happens before anyone opens anything. Best-effort and skipped when it
  /// would change nothing, so an idle list does not write on every snapshot.
  Future<void> markDelivered({
    required String chatId,
    required String uid,
  }) async {
    try {
      await _chats.doc(chatId).update({'deliveredAt.$uid': DateTime.now()});
    } catch (_) {
      // Offline, or a chat this user can no longer reach. A missing second
      // tick is not worth surfacing to anybody.
    }
  }

  /// Chats the user participates in, most recent first (sorted client-side to
  /// avoid a composite index), with the ones they hid left out.
  Stream<List<ChatModel>> streamUserChats(String uid) {
    return _chats
        .where('participants', arrayContains: uid)
        .snapshots()
        .map((s) {
      final chats = s.docs
          .map((d) => ChatModel.fromFirestore(d.data(), d.id))
          .where((c) => !c.isHiddenFor(uid))
          .toList();
      chats.sort((a, b) {
        final at = a.lastMessageAt ?? a.createdAt;
        final bt = b.lastMessageAt ?? b.createdAt;
        return bt.compareTo(at);
      });
      return chats;
    });
  }
}
