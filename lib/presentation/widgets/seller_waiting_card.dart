import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/chat_dates.dart';
import '../../core/utils/meeting_dates.dart';
import '../../data/models/car_meeting.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/meeting_provider.dart';
import 'action_row.dart';
import 'app_card.dart';

/// What a seller has to answer or turn up to, for one listing.
///
/// Built from the conversations themselves, so there is nothing here that did
/// not happen.
class SellerWaitingCard extends ConsumerWidget {
  const SellerWaitingCard({super.key, required this.carId});
  final String carId;

  /// Each conversation's meeting is a live read of its own. The newest ones
  /// are the ones with something coming up.
  static const _chatsRead = 15;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authStateProvider).valueOrNull?.uid;
    final all = ref.watch(userChatsProvider).valueOrNull;
    // Not known yet, or not reachable. "Nothing is waiting" would be a guess.
    if (uid == null || all == null) return const SizedBox.shrink();

    final blocked = ref.watch(blockedUidsProvider);
    final unread = [
      for (final c in ref.watch(unreadChatsProvider))
        if (c.carId == carId && c.sellerId == uid) c,
    ];
    final chats = all
        .where((c) =>
            c.carId == carId &&
            c.sellerId == uid &&
            !blocked.contains(c.otherParticipant(uid)))
        .take(_chatsRead);

    final now = DateTime.now();
    final meetings = <(String, CarMeeting)>[
      for (final c in chats)
        if (ref.watch(chatMeetingProvider(c.id)).valueOrNull case final m?
            when !m.isPast(now) &&
                (m.status == MeetingStatus.agreed ||
                    (m.status == MeetingStatus.proposed &&
                        m.proposedBy != uid)))
          (c.id, m),
    ]..sort((a, b) => a.$2.at.compareTo(b.$2.at));

    String when(DateTime d) =>
        '${MeetingDates.chip(d)} בשעה ${ChatDates.time(d)}';

    final rows = <Widget>[
      if (unread.isNotEmpty)
        ActionRow(
          icon: Icons.mark_chat_unread_outlined,
          label: unread.length == 1
              ? 'הודעה חדשה מקונה'
              : 'הודעות חדשות מ-${unread.length} קונים',
          detail: unread.length == 1 ? unread.first.lastMessage : null,
          onTap: () => unread.length == 1
              ? context.push('/chat/${unread.first.id}')
              : context.go('/chats'),
        ),
      for (final (chatId, m) in meetings)
        ActionRow(
          icon: m.status == MeetingStatus.agreed
              ? Icons.event_available_outlined
              : Icons.edit_calendar_outlined,
          label: m.status == MeetingStatus.agreed
              ? 'קבעתם להראות את הרכב'
              : 'קונה מציע להיפגש',
          detail: when(m.at),
          onTap: () => context.push('/chat/$chatId'),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('מחכה לכם',
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: AppSpace.md),
          if (rows.isEmpty)
            Text('אין כרגע הודעות חדשות או פגישות קרובות.',
                style: context.text.bodySmMuted)
          else
            AppCard(
              padding: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ActionRows(rows: rows),
            ),
        ],
      ),
    );
  }
}
