import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import 'icon_tile.dart';

/// One row of a card of actions: tile, label, chevron.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.detail,
    this.busy = false,
  });

  final IconData icon;
  final String label;

  /// A quieter second line, when the label alone leaves a question.
  final String? detail;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.md,
        ),
        child: Row(
          children: [
            IconTile(icon: icon, size: 36),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (detail case final detail?) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodySmMuted,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            busy
                ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : Icon(
                  Icons.chevron_right_rounded,
                  color: context.colors.textSubtle,
                ),
          ],
        ),
      ),
    );
  }
}

/// Rows in one card, with a hairline between them.
class ActionRows extends StatelessWidget {
  const ActionRows({super.key, required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, color: context.colors.cardBorder),
          row,
        ],
      ],
    );
  }
}
