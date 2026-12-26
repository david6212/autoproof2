import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/chat_dates.dart';
import '../../../data/models/car_model.dart';
import '../../../data/models/chat_model.dart';
import '../../../data/models/message_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../providers/chat_provider.dart';
import '../../widgets/chat_bubble_widget.dart';
import '../../widgets/chat_safety.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/meeting_card.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Opening the conversation is what clears its notification. Deferred to
    // after the first frame so the write never happens during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(markChatReadProvider).call(widget.chatId);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    // The list runs from the bottom up, so zero is the newest message.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    try {
      await ref.read(sendMessageProvider).call(widget.chatId, text);
    } catch (e) {
      if (!mounted) return;
      // Give the words back. They used to be gone: the field was cleared, the
      // write refused, and nothing on screen said either thing.
      if (_controller.text.isEmpty) {
        _controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        // A refusal is not a hiccup: trying again will not help. It says
        // what is true and not why, because a block is not announced.
        SnackBar(
          content: Text(e is FirebaseException && e.code == 'permission-denied'
              ? 'אי אפשר לשלוח הודעות בשיחה הזו.'
              : 'ההודעה לא נשלחה. נסו שוב.'),
        ),
      );
    }
  }

  /// Puts a suggestion in the field, unsent: it is a start, and the person
  /// decides whether it is what they want to say.
  void _suggest(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    // A message that arrives while the thread is on screen has been seen, so
    // clear it too rather than badging a conversation the user is reading.
    ref.listen(messagesProvider(widget.chatId), (_, __) {
      ref.read(markChatReadProvider).call(widget.chatId);
    });

    final chatAsync = ref.watch(chatProvider(widget.chatId));
    final messagesAsync = ref.watch(messagesProvider(widget.chatId));
    final me = ref.watch(authStateProvider).valueOrNull?.uid ?? '';
    final chat = chatAsync.valueOrNull;
    final other = chat?.otherParticipant(me) ?? '';
    final blocked = ref.watch(blockedUidsProvider).contains(other);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'חזרה',
          onPressed: () => popOrHome(context),
        ),
        // No retry on a failure: this is only the title, and the message list
        // below carries the real failure and the real button.
        title: chat == null
            ? const Text(AppStrings.appName)
            : _Header(chat: chat, me: me),
        actions: [
          if (chat != null && me.isNotEmpty && other.isNotEmpty && other != me)
            ChatSafetyMenu(chat: chat, blocked: blocked),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const _InfoBanner(),
            if (chat != null && me.isNotEmpty)
              MeetingCard(chat: chat, me: me, blocked: blocked),
            Expanded(
              child: messagesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => ErrorRetry(
                  message: 'לא הצלחנו לטעון את ההודעות',
                  onRetry: () =>
                      ref.invalidate(messagesProvider(widget.chatId)),
                ),
                data: (messages) => messages.isEmpty
                    ? _EmptyChat(
                        isSeller: chat != null && chat.sellerId == me,
                        blocked: blocked,
                        onSuggest: _suggest,
                      )
                    : _Thread(
                        messages: messages,
                        chat: chat,
                        me: me,
                        controller: _scroll,
                      ),
              ),
            ),
            if (blocked)
              BlockedBar(otherUid: other)
            else
              _InputBar(
                controller: _controller,
                focus: _focus,
                onSend: _send,
                leading: chat == null || me.isEmpty || other == me
                    ? null
                    : MeetingButton(chat: chat),
              ),
          ],
        ),
      ),
    );
  }
}

/// The messages, newest at the bottom, with a line wherever the day changes.
class _Thread extends StatelessWidget {
  const _Thread({
    required this.messages,
    required this.chat,
    required this.me,
    required this.controller,
  });

  final List<MessageModel> messages;
  final ChatModel? chat;
  final String me;
  final ScrollController controller;

  Future<void> _copy(BuildContext context, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('ההודעה הועתקה')));
  }

  @override
  Widget build(BuildContext context) {
    // Reversed, so a conversation opens on its last message. It used to open
    // on the first and animate down, on every rebuild — which also pulled
    // anybody reading back up the thread down to the end again.
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      itemCount: messages.length,
      itemBuilder: (context, fromEnd) {
        final i = messages.length - 1 - fromEnd;
        final m = messages[i];
        final mine = m.senderId == me;
        final newDay = i == 0 ||
            !ChatDates.sameDay(messages[i - 1].createdAt, m.createdAt);
        final follows = !newDay && messages[i - 1].senderId == m.senderId;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (newDay) _DayLine(ChatDates.day(m.createdAt)),
            ChatBubble(
              text: m.text,
              isMine: mine,
              time: ChatDates.time(m.createdAt),
              follows: follows,
              onLongPress: () => _copy(context, m.text),
              // Computed from the chat's own lastRead/deliveredAt stamps
              // rather than stored per message: the same two fields already
              // answer it for every message at once, so a conversation costs
              // no extra writes to show its ticks.
              status: mine && chat != null
                  ? chat!.statusOf(m.createdAt, chat!.otherParticipant(me))
                  : null,
            ),
          ],
        );
      },
    );
  }
}

class _DayLine extends StatelessWidget {
  const _DayLine(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: AppSpace.sm),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: context.colors.cardBorder),
        ),
        child: Text(label, style: context.text.caption),
      ),
    );
  }
}

/// Which car this is about, and who is on the other side. Tapping it goes to
/// the listing.
class _Header extends ConsumerWidget {
  const _Header({required this.chat, required this.me});
  final ChatModel chat;
  final String me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No tick beside the role. Next to a person it reads "verified
    // seller", which the app does not claim (the chat list dropped it for
    // the same reason).
    final role = me == chat.sellerId ? 'קונה מתעניין' : 'מוכר';
    final car = ref.watch(carByIdProvider(chat.carId)).valueOrNull;
    // Whether the car is still there to talk about, when it no longer is.
    final state = switch (car?.status) {
      CarStatus.sold => ' · הרכב נמכר',
      CarStatus.removed => ' · המודעה הוסרה',
      _ => '',
    };
    const fallback = IconTile(icon: Icons.directions_car_rounded, size: 40);

    final row = Row(
      children: [
        chat.carPhoto.isEmpty
            ? fallback
            : ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: CachedNetworkImage(
                  imageUrl: chat.carPhoto,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => fallback,
                ),
              ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                chat.carTitle.isEmpty ? role : chat.carTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.subtitle.copyWith(fontWeight: FontWeight.w800),
              ),
              Text(
                '$role$state',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.caption,
              ),
            ],
          ),
        ),
      ],
    );

    // Expired or erased: there is no page to go to.
    if (car == null) return row;
    return Semantics(
      button: true,
      hint: 'מעבר למודעה',
      child: InkWell(
        onTap: () => context.push('/car/${chat.carId}'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
          child: Row(
            children: [
              Expanded(child: row),
              Icon(Icons.chevron_right_rounded,
                  color: context.colors.textSubtle),
              const SizedBox(width: AppSpace.md),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner();

  @override
  Widget build(BuildContext context) {
    // Was a full-width strip reading just "מוכר" — what was left after the
    // legal pass removed "verified". Now it carries the one thing worth
    // reading before a deal.
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        0,
      ),
      padding: const EdgeInsets.symmetric(
        vertical: AppSpace.sm,
        horizontal: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: context.colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Icon(
            Icons.shield_outlined,
            size: 18,
            color: context.colors.tealText2,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              AppStrings.chatSafetyNote,
              style: AppText.bodySm.copyWith(
                color: context.colors.tealText2,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({
    required this.isSeller,
    required this.blocked,
    required this.onSuggest,
  });

  final bool isSeller;

  /// Nothing can be sent, so nothing is suggested.
  final bool blocked;
  final ValueChanged<String> onSuggest;

  /// What a buyer needs to know before travelling to see a car.
  static const _openers = [
    'היי, הרכב עדיין זמין?',
    'מתי אפשר לבוא לראות את הרכב?',
    'אפשר לראות תיעוד של הטיפולים?',
  ];

  @override
  Widget build(BuildContext context) {
    return Center(
      // Scrolls, because the keyboard takes half of the space it stands in.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          children: [
            const HeroIcon(icon: Icons.chat_bubble_outline_rounded),
            const SizedBox(height: AppSpace.lg),
            Text(
              isSeller || blocked
                  ? 'עוד לא נשלחה הודעה'
                  : 'מה תרצו לשאול את המוכר?',
              textAlign: TextAlign.center,
              style: AppText.title.copyWith(fontWeight: FontWeight.w800),
            ),
            if (!blocked) ...[
            const SizedBox(height: AppSpace.xs),
            Text(
              isSeller
                  ? 'הקונה פתח את השיחה ועוד לא כתב. אפשר לכתוב ראשונים.'
                  : 'בחרו שאלה כהתחלה, או כתבו משלכם. שום דבר לא נשלח עד '
                      'שתלחצו על שליחה.',
              textAlign: TextAlign.center,
              style: context.text.bodySmMuted,
            ),
            ],
            if (!isSeller && !blocked) ...[
              const SizedBox(height: AppSpace.lg),
              for (final q in _openers)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.sm),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.lg,
                        vertical: AppSpace.md,
                      ),
                    ),
                    onPressed: () => onSuggest(q),
                    child: Text(q, textAlign: TextAlign.center),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.focus,
    required this.onSend,
    this.leading,
  });

  /// The ceiling `firestore.rules` puts on a message. Past it the write is
  /// refused, so the field stops there rather than accept a lost message.
  static const _maxLength = 2000;

  static final _pill = OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide.none,
  );
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onSend;

  /// Before the field: setting a meeting.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.sm,
        AppSpace.md,
        AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.cardBorder)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (leading != null) leading!,
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              // Grows with the text. `text` and not `multiline`, so the
              // keyboard's action key still sends.
              minLines: 1,
              maxLines: 5,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.send,
              inputFormatters: [LengthLimitingTextInputFormatter(_maxLength)],
              // Keeps the keyboard up for the next message.
              onEditingComplete: () {},
              onSubmitted: (_) => onSend(),
              decoration: InputDecoration(
                hintText: 'הקלידו הודעה…',
                filled: true,
                fillColor: context.colors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                // Every state, not just `border`: the theme's enabled and
                // focused borders would otherwise draw inside the pill.
                border: _pill,
                enabledBorder: _pill,
                focusedBorder: _pill,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (context, value, _) => IconButton.filled(
              tooltip: 'שליחה',
              style: IconButton.styleFrom(
                backgroundColor: context.colors.tealFill,
                foregroundColor: context.colors.onBrand,
                fixedSize: const Size(48, 48),
              ),
              icon: const Icon(Icons.send_rounded),
              onPressed: value.text.trim().isEmpty ? null : onSend,
            ),
          ),
        ],
      ),
    );
  }
}
