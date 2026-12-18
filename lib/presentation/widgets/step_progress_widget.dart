import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';

/// A "step X / total" progress bar for the verification flow.
class StepProgress extends StatelessWidget {
  const StepProgress({
    super.key,
    required this.current,
    this.total = 3,
    this.label,
  });

  final int current; // 1-based
  final int total;

  /// What this step is, said next to where it is. "שלב 2 מתוך 4" alone tells
  /// a seller how far they are and nothing about what is left.
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: List.generate(total, (i) {
            final done = i < current;
            return Expanded(
              child: Container(
                // Thinner than it was: a progress bar is a hint about where
                // you are, not a component in its own right.
                height: 4,
                margin: EdgeInsets.only(left: i == total - 1 ? 0 : 6),
                decoration: BoxDecoration(
                  // The fill token, because this is a filled bar. `teal` is
                  // the identity colour and stays on the mark.
                  color:
                      done ? context.colors.tealFill : context.colors.cardBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 8),
        Text(
          label == null
              ? 'שלב $current מתוך $total'
              : 'שלב $current מתוך $total · $label',
          style: TextStyle(color: context.colors.textMuted, fontSize: 13),
        ),
      ],
    );
  }
}
