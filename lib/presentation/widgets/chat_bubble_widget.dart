import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../data/models/message_model.dart';
import 'message_ticks.dart';

/// A single chat message bubble. Buyer/own messages are teal on the right;
/// the other party's are grey on the left.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.text,
    required this.isMine,
    required this.time,
    this.status,
  });

  final String text;
  final bool isMine;
  final String time;

  /// Only set on your own messages. Null on the other person's — a tick there
  /// would be reporting back something you did yourself.
  final MessageStatus? status;

  @override
  Widget build(BuildContext context) {
    // tealFill, not teal: white text on the identity green is 3.96:1.
    final bg = isMine ? context.colors.tealFill : context.colors.surface;
    final fg = isMine ? context.colors.onBrand : context.colors.textPrimary;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(isMine ? 20 : 6),
            bottomRight: Radius.circular(isMine ? 6 : 20),
          ),
          border: isMine
              ? null
              : Border.all(color: context.colors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: TextStyle(color: fg, fontSize: 15)),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  time,
                  style: TextStyle(
                    color: isMine
                        ? MessageTicks.onBubble(context)
                        : context.colors.textSubtle,
                    fontSize: 9.5,
                  ),
                ),
                if (isMine && status != null) ...[
                  const SizedBox(width: 4),
                  MessageTicks(status: status!),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
