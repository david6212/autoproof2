import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../core/utils/meeting_dates.dart';
import '../../data/models/car_meeting.dart';
import '../../data/models/chat_model.dart';
import '../../data/repositories/meeting_repository.dart';
import 'auth_provider.dart';
import 'chat_provider.dart';

final meetingRepositoryProvider =
    Provider<MeetingRepository>((ref) => MeetingRepository());

/// The switch, as a provider so tests can cover both positions of it.
final meetingsEnabledProvider =
    Provider<bool>((ref) => AppConfig.meetingsEnabled);

/// The meeting of one conversation, live.
final chatMeetingProvider =
    StreamProvider.autoDispose.family<CarMeeting?, String>((ref, chatId) {
  if (!ref.watch(meetingsEnabledProvider)) return Stream.value(null);
  // Only who and which car: a chat document moves with every message, and the
  // stream must not start over each time.
  final key = ref.watch(chatProvider(chatId).select((c) {
    final chat = c.valueOrNull;
    return chat == null ? null : (chat.carId, chat.buyerId);
  }));
  final chat = ref.read(chatProvider(chatId)).valueOrNull;
  if (key == null || chat == null || key.$1.isEmpty || key.$2.isEmpty) {
    return Stream.value(null);
  }
  return ref.watch(meetingRepositoryProvider).stream(chat);
});

/// How many people have a meeting agreed about a listing.
final carMeetingsCountProvider =
    StreamProvider.autoDispose.family<int, String>((ref, carId) {
  if (!ref.watch(meetingsEnabledProvider)) return Stream.value(0);
  return ref.watch(meetingRepositoryProvider).streamCount(carId);
});

/// Proposing, agreeing and calling off, each with the message that tells the
/// other side.
///
/// The message is an ordinary one, so it is unread like any other, and an
/// older version of the app shows it. It follows the meeting and never blocks
/// it: a meeting that was called off is off even if the note about it was not
/// delivered.
class MeetingActions {
  MeetingActions(this._ref);
  final Ref _ref;

  Future<void> propose(ChatModel chat, DateTime at) => _act(
        chat,
        (uid) => _repo.propose(chat: chat, uid: uid, at: at),
        'אפשר להיפגש לראות את הרכב ב${MeetingDates.full(at)}?',
      );

  Future<void> agree(ChatModel chat, CarMeeting m) => _act(
        chat,
        (uid) => _repo.agree(chat: chat, uid: uid, meeting: m),
        'קבענו: ${MeetingDates.full(m.at)}.',
      );

  Future<void> cancel(ChatModel chat, CarMeeting m) => _act(
        chat,
        (uid) => _repo.cancel(chat: chat, uid: uid, meeting: m),
        switch (m.status) {
          _ when m.isPast(DateTime.now()) =>
            'סימנתי שלא נפגשנו ב${MeetingDates.full(m.at)}.',
          MeetingStatus.agreed =>
            'הפגישה ב${MeetingDates.full(m.at)} מבוטלת מצידי.',
          _ when m.proposedBy == _uid =>
            'ההצעה להיפגש ב${MeetingDates.full(m.at)} כבר לא רלוונטית.',
          _ => 'המועד ${MeetingDates.full(m.at)} לא מתאים לי.',
        },
      );

  MeetingRepository get _repo => _ref.read(meetingRepositoryProvider);
  String? get _uid => _ref.read(authStateProvider).valueOrNull?.uid;

  Future<void> _act(ChatModel chat, Future<void> Function(String uid) write,
      String message) async {
    final uid = _uid;
    if (uid == null) return;
    await write(uid);
    try {
      await _ref.read(sendMessageProvider).call(chat.id, message);
    } catch (_) {
      // Refused after a block, or lost. The card already says what is true.
    }
  }
}

final meetingActionsProvider =
    Provider<MeetingActions>((ref) => MeetingActions(ref));
