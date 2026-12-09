import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/constants/app_strings.dart';
import '../../../data/models/chat_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../widgets/chat_bubble_widget.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/icon_tile.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _controller = TextEditingController();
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
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _controller.clear();
    await ref.read(sendMessageProvider).call(widget.chatId, text);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _time(DateTime d) {
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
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

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
        title: chatAsync.when(
          data: (chat) => _Header(chat: chat, me: me),
          loading: () => const Text(AppStrings.appName),
          // Deliberately no retry: this is only the app-bar title, and the
          // message list below carries the real failure and the real button.
          // Two retries for one failed load would be one too many.
          error: (_, __) => const Text(AppStrings.appName),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const _InfoBanner(),
            Expanded(
              child: messagesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (_, __) => ErrorRetry(
                      message: 'לא הצלחנו לטעון את ההודעות',
                      onRetry:
                          () => ref.invalidate(messagesProvider(widget.chatId)),
                    ),
                data: (messages) {
                  if (messages.isEmpty) return const _EmptyChat();
                  _scrollToBottom();
                  return ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: messages.length,
                    itemBuilder: (context, i) {
                      final m = messages[i];
                      final mine = m.senderId == me;
                      return ChatBubble(
                        text: m.text,
                        isMine: mine,
                        time: _time(m.createdAt),
                        // Computed from the chat's own lastRead/deliveredAt
                        // stamps rather than stored per message: the same two
                        // fields already answer it for every message at once,
                        // so a conversation costs no extra reads and no extra
                        // writes to show its ticks.
                        status:
                            mine && chat != null
                                ? chat.statusOf(
                                  m.createdAt,
                                  chat.otherParticipant(me),
                                )
                                : null,
                      );
                    },
                  );
                },
              ),
            ),
            _InputBar(controller: _controller, onSend: _send),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.chat, required this.me});
  final ChatModel? chat;
  final String me;

  @override
  Widget build(BuildContext context) {
    final isSeller = chat != null && me == chat!.sellerId;
    final title = isSeller ? 'קונה מתעניין' : 'מוכר';
    // No tick beside the title. Next to a person it reads "verified
    // seller", which the app does not claim (the chat list dropped it for
    // the same reason). It was also white on what is now a light bar.
    // The car name was tealLight on that bar too — about 1.1:1, invisible.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
        if (chat != null && chat!.carTitle.isNotEmpty)
          Text(
            chat!.carTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.caption,
          ),
      ],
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
  const _EmptyChat();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const HeroIcon(icon: Icons.chat_bubble_outline_rounded),
          const SizedBox(height: AppSpace.lg),
          Text(
            'שלחו הודעה ראשונה למוכר',
            style: AppText.title.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({required this.controller, required this.onSend});

  static final _pill = OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide.none,
  );
  final TextEditingController controller;
  final VoidCallback onSend;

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
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: InputDecoration(
                hintText: 'הקלידו הודעה…',
                filled: true,
                fillColor: context.colors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                // Every state, not just `border`: the theme's enabled and
                // focused borders would otherwise draw inside the pill.
                border: _pill,
                enabledBorder: _pill,
                focusedBorder: _pill,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'שליחה',
            style: IconButton.styleFrom(
              backgroundColor: context.colors.tealFill,
              foregroundColor: context.colors.onBrand,
              fixedSize: const Size(48, 48),
            ),
            icon: const Icon(Icons.send_rounded),
            onPressed: onSend,
          ),
        ],
      ),
    );
  }
}
