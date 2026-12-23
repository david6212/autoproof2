import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/utils/chat_dates.dart';
import '../../../data/models/chat_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text.dart';
import '../../widgets/app_card.dart';
import '../../widgets/chat_safety.dart';
import '../../widgets/guest_prompt_view.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/glass.dart';
import '../../widgets/icon_tile.dart';

class ChatListScreen extends ConsumerWidget {
  const ChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(authStateProvider).valueOrNull?.uid ?? '';
    final isGuest = me.isEmpty;
    final chatsAsync = ref.watch(userChatsProvider);
    // The second tick. Watched but never read: opening this list is the moment
    // a message has demonstrably reached this device, which is the only
    // definition of "delivered" available without push notifications.
    ref.watch(markDeliveredProvider);
    final blocked = ref.watch(blockedPeopleProvider).valueOrNull ?? const [];
    final blockedUids = ref.watch(blockedUidsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('צ\'אטים')),
      // Not the bottom: the list runs on under the shell's glass bar.
      body: SafeArea(
        bottom: false,
        child:
            isGuest
                ? Padding(
                  padding: EdgeInsets.only(bottom: navClearance(context)),
                  child: const GuestPromptView(
                    icon: Icons.chat_bubble_outline,
                    title: 'שיחות עם מוכרים וקונים',
                    body: 'התחברו כדי לפתוח שיחות עם בעלי הרכבים.',
                  ),
                )
                : chatsAsync.when(
                  loading: () => const ChatListSkeleton(),
                  error:
                      (_, __) => Padding(
                        padding: EdgeInsets.only(bottom: navClearance(context)),
                        child: ErrorRetry(
                          message: 'לא הצלחנו לטעון את השיחות',
                          onRetry: () => ref.invalidate(userChatsProvider),
                        ),
                      ),
                  data: (all) {
                    final chats = [
                      for (final c in all)
                        if (!blockedUids.contains(c.otherParticipant(me))) c,
                    ];
                    if (chats.isEmpty && blocked.isEmpty) {
                      return Padding(
                        padding: EdgeInsets.only(bottom: navClearance(context)),
                        child: const _EmptyChats(),
                      );
                    }
                    // Cards with their own margin, not divided list tiles — the rest
                    // of the app puts content on cards over the page colour, and a
                    // full-bleed white list was the last surface that did not.
                    return ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        AppSpace.lg,
                        AppSpace.md,
                        AppSpace.lg,
                        AppSpace.xl + navClearance(context),
                      ),
                      itemCount: chats.length + (blocked.isEmpty ? 0 : 1),
                      itemBuilder:
                          (context, i) =>
                              i == chats.length
                                  ? _Blocked(people: blocked)
                                  : _ChatTile(
                                    chat: chats[i],
                                    me: me,
                                    onHide:
                                        () => _confirmHide(
                                          context,
                                          ref,
                                          chats[i],
                                          me,
                                        ),
                                  ),
                    );
                  },
                ),
      ),
    );
  }
}

/// Long-press to remove a finished conversation from your own list.
///
/// It asks first, and it says plainly that the other side keeps their copy —
/// people reach for this expecting a delete, and finding out afterwards that
/// the seller can still see everything would be a nasty surprise. It also says
/// a new message brings it back, so nobody uses this expecting to be left
/// alone.
Future<void> _confirmHide(
  BuildContext context,
  WidgetRef ref,
  ChatModel chat,
  String me,
) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    builder:
        (c) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: AppSpace.md),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                child: Text(
                  'להסיר את השיחה מהרשימה שלכם? היא תישאר אצל הצד השני, ואם '
                  'תגיע הודעה חדשה היא תחזור.',
                  textAlign: TextAlign.center,
                  style: Theme.of(c).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('הסירו מהרשימה'),
                onTap: () => Navigator.of(c).pop(true),
              ),
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('ביטול'),
                onTap: () => Navigator.of(c).pop(false),
              ),
            ],
          ),
        ),
  );
  if (ok != true) return;

  await ref.read(hideChatProvider)(chat.id);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('השיחה הוסרה מהרשימה'),
        action: SnackBarAction(
          label: 'ביטול',
          onPressed: () => ref.read(hideChatProvider)(chat.id, hide: false),
        ),
      ),
    );
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({required this.chat, required this.me, required this.onHide});
  final ChatModel chat;
  final String me;
  final VoidCallback onHide;

  /// The last message, and whose it was: without it "כן, מחר בחמש" does not
  /// say which side agreed.
  String get _preview {
    if (chat.lastMessage.isEmpty) return 'עוד לא נשלחה הודעה';
    return chat.lastSenderId == me
        ? 'אתם: ${chat.lastMessage}'
        : chat.lastMessage;
  }

  @override
  Widget build(BuildContext context) {
    final isSeller = me == chat.sellerId;
    final role = isSeller ? 'קונה מתעניין' : 'מוכר';
    final unread = chat.isUnreadFor(me);

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => context.push('/chat/${chat.id}'),
      onLongPress: onHide,
      child: Row(
        children: [
          // The car, not a person: a rounded square reads as a photo of a
          // thing, where a circle reads as someone's avatar.
          chat.carPhoto.isNotEmpty
              ? ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: CachedNetworkImage(
                  imageUrl: chat.carPhoto,
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                  errorWidget:
                      (_, __, ___) => const IconTile(
                        icon: Icons.directions_car_rounded,
                        size: 52,
                      ),
                ),
              )
              : const IconTile(icon: Icons.directions_car_rounded, size: 52),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The bare `Icons.verified` tick that used to sit here is
                // gone. Unlabelled, next to a person, it says "this seller is
                // verified" — which the app explicitly does not claim: the
                // check compares a PLATE against the registry and never
                // establishes anyone's identity or ownership. The seller-type
                // badge on the listing is where classification belongs, with
                // words attached.
                //
                // The car leads (12/2026). Every row a buyer had read "מוכר"
                // and the car's name was not on the list at all, so three
                // conversations could only be told apart by opening them.
                Text(
                  chat.carTitle.isEmpty ? role : chat.carTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.subtitle.copyWith(
                    fontWeight: unread ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
                if (chat.carTitle.isNotEmpty)
                  Text(role, style: context.text.micro),
                const SizedBox(height: AppSpace.xxs),
                Text(
                  _preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm.copyWith(
                    color:
                        unread
                            ? context.colors.textPrimary
                            : context.colors.textMuted,
                    fontWeight: unread ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                chat.lastMessageAt == null
                    ? ''
                    : ChatDates.stamp(chat.lastMessageAt!),
                style: context.text.micro,
              ),
              if (unread) ...[
                const SizedBox(height: AppSpace.xs + 1),
                Semantics(
                  label: 'הודעה חדשה',
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: context.colors.tealFill,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Everybody this person blocked, folded away under the conversations.
///
/// Built from the blocks themselves and not from the chats: a conversation
/// that was also hidden would otherwise leave a block nobody could undo.
class _Blocked extends ConsumerWidget {
  const _Blocked({required this.people});
  final List<BlockedPerson> people;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Theme(
        // The tile draws two lines of its own when open, inside the card's.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Icon(Icons.block_rounded, color: context.colors.textMuted),
          title: Text(
            'חסומים (${people.length})',
            style: AppText.subtitle.copyWith(fontWeight: FontWeight.w700),
          ),
          children: [
            for (final p in people)
              ListTile(
                title: Text(
                  p.carTitle.isEmpty ? 'שיחה' : p.carTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm,
                ),
                onTap:
                    p.chatId.isEmpty
                        ? null
                        : () => context.push('/chat/${p.chatId}'),
                trailing: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.tealText2,
                  ),
                  onPressed: () => unblock(context, ref, p.uid),
                  child: const Text('ביטול החסימה'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyChats extends StatelessWidget {
  const _EmptyChats();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const HeroIcon(icon: Icons.chat_bubble_outline_rounded),
          const SizedBox(height: AppSpace.lg),
          Text(
            'אין עדיין שיחות',
            style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            'שיחות עם מוכרים וקונים יופיעו כאן',
            style: context.text.bodyMuted,
          ),
        ],
      ),
    );
  }
}
