import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import '../../data/models/chat_model.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import 'report_sheet.dart';

/// Blocking and reporting the other side of a conversation.

/// Why somebody is reporting a conversation. Each names what happened in it,
/// not what kind of person did it.
const chatReportReasons = [
  'הטרדה או איומים',
  'תוכן פוגעני או מיני',
  'חשד להונאה',
  'בקשה לתשלום מראש או לפרטים אישיים',
  'התחזות למישהו אחר',
  'הודעות פרסום חוזרות',
  'סיבה אחרת',
];

void _say(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// [done] is said only when something else on screen does not say it: in the
/// conversation the field is replaced by [BlockedBar], and a message at the
/// bottom would cover the bar's own "undo".
Future<void> _block(
  BuildContext context,
  WidgetRef ref,
  ChatModel chat, {
  String? done,
}) async {
  final uid = ref.read(authStateProvider).valueOrNull?.uid;
  if (uid == null) return;
  try {
    await ref.read(chatRepositoryProvider).block(uid: uid, chat: chat);
    if (context.mounted && done != null) _say(context, done);
  } catch (_) {
    if (context.mounted) _say(context, 'החסימה לא נשמרה. נסו שוב.');
  }
}

/// Asks first, and says what a block does and does not do: old messages stay,
/// and the other side is not told but will notice if they try to write.
Future<void> confirmBlock(
  BuildContext context,
  WidgetRef ref,
  ChatModel chat,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder:
        (c) => AlertDialog(
          title: const Text('לחסום את הצד השני?'),
          content: const Text(
            'שניכם לא תוכלו לשלוח הודעות זה לזה, גם לא על רכב אחר. ההודעות '
            'הקיימות נשארות אצל שניכם.\n\n'
            'לא נשלחת הודעה על החסימה, אבל מי שינסה לכתוב לכם יראה שאי אפשר '
            'לשלוח.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: const Text('ביטול'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: c.colors.errorRed),
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('חסימה'),
            ),
          ],
        ),
  );
  if (ok == true && context.mounted) await _block(context, ref, chat);
}

Future<void> unblock(
  BuildContext context,
  WidgetRef ref,
  String otherUid,
) async {
  final uid = ref.read(authStateProvider).valueOrNull?.uid;
  if (uid == null) return;
  try {
    await ref
        .read(chatRepositoryProvider)
        .unblock(uid: uid, otherUid: otherUid);
    if (context.mounted) _say(context, 'החסימה בוטלה.');
  } catch (_) {
    if (context.mounted) _say(context, 'החסימה לא בוטלה. נסו שוב.');
  }
}

Future<void> reportChat(
  BuildContext context,
  WidgetRef ref,
  ChatModel chat, {
  required bool blocked,
}) async {
  final uid = ref.read(authStateProvider).valueOrNull?.uid;
  if (uid == null) return;
  final sent = await showReportSheet(
    context,
    title: 'דיווח על השיחה',
    // The operator does not get the messages, so a reporter who thinks they
    // do would leave out the one thing that matters.
    intro:
        'הדיווח נשלח אלינו בלבד, והצד השני לא רואה אותו. ההודעות עצמן לא '
        'נשלחות איתו: אם יש משפט חשוב, כתבו אותו בפרטים.',
    reasons: chatReportReasons,
    offerBlock: !blocked,
    onSend:
        (note) => ref
            .read(chatRepositoryProvider)
            .report(uid: uid, chat: chat, note: note),
  );
  if (sent == null || !context.mounted) return;
  final said =
      sent.filed
          ? 'הדיווח נשלח. נבדוק אותו ונטפל בהתאם.'
          : 'כבר דיווחתם על השיחה הזו, והדיווח ממתין לבדיקה.';
  if (sent.alsoBlock) {
    await _block(context, ref, chat, done: '$said הצד השני נחסם.');
  } else {
    _say(context, said);
  }
}

/// The menu in the conversation's title bar.
class ChatSafetyMenu extends ConsumerWidget {
  const ChatSafetyMenu({super.key, required this.chat, required this.blocked});

  final ChatModel chat;
  final bool blocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<void Function()>(
      tooltip: 'דיווח וחסימה',
      color: context.colors.surface,
      surfaceTintColor: Colors.transparent,
      onSelected: (run) => run(),
      itemBuilder:
          (_) => [
            PopupMenuItem(
              value: () => reportChat(context, ref, chat, blocked: blocked),
              child: const Text('דיווח על השיחה'),
            ),
            if (!blocked)
              PopupMenuItem(
                value: () => confirmBlock(context, ref, chat),
                child: const Text('חסימת הצד השני'),
              )
            else
              PopupMenuItem(
                value:
                    () => unblock(
                      context,
                      ref,
                      chat.otherParticipant(
                        ref.read(authStateProvider).valueOrNull?.uid ?? '',
                      ),
                    ),
                child: const Text('ביטול החסימה'),
              ),
          ],
    );
  }
}

/// Stands where the message field was, once the other side is blocked.
class BlockedBar extends ConsumerWidget {
  const BlockedBar({super.key, required this.otherUid});

  final String otherUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.cardBorder)),
      ),
      child: Row(
        children: [
          Icon(Icons.block_rounded, color: context.colors.textMuted, size: 20),
          const SizedBox(width: AppSpace.sm),
          const Expanded(
            child: Text(
              'חסמתם את הצד השני. אי אפשר לשלוח הודעות.',
              style: AppText.bodySm,
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: context.colors.tealText2,
            ),
            onPressed: () => unblock(context, ref, otherUid),
            child: const Text('ביטול החסימה'),
          ),
        ],
      ),
    );
  }
}
