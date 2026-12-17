import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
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
    this.follows = false,
    this.onLongPress,
  });

  final String text;
  final bool isMine;
  final String time;

  /// Only set on your own messages. Null on the other person's — a tick there
  /// would be reporting back something you did yourself.
  final MessageStatus? status;

  /// Whether the message above is from the same person, the same day. The
  /// bubble then sits close to it, so a run of messages reads as one turn.
  final bool follows;

  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    // tealFill, not teal: white text on the identity green is 3.96:1.
    final bg = isMine ? context.colors.tealFill : context.colors.surface;
    final fg = isMine ? context.colors.onBrand : context.colors.textPrimary;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          constraints: BoxConstraints(
            // Capped for a desktop window, where three quarters is a paragraph
            // too wide to read.
            maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.78, 460),
          ),
          margin: EdgeInsets.fromLTRB(12, follows ? 2 : 8, 12, 2),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(isMine ? 20 : 6),
              bottomRight: Radius.circular(isMine ? 6 : 20),
            ),
            border:
                isMine ? null : Border.all(color: context.colors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: AppText.body.copyWith(color: fg, height: 1.4)),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    time,
                    style: TextStyle(
                      color:
                          isMine
                              ? MessageTicks.onBubble(context)
                              : context.colors.textMuted,
                      fontSize: 11,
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
      ),
    );
  }
}
