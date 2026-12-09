import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';
import 'app_card.dart';
import 'icon_tile.dart';

/// One group of a form: a card with a heading and the fields that belong
/// together under it.
///
/// The 12/2026 redesign's answer to forms that were a single run of eight
/// outlined boxes, where "when" and "how much" looked like one question.
/// Grouping is the information: what was done, when and where, what it cost.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconTile(icon: icon, size: 30),
                const SizedBox(width: AppSpace.sm),
                Text(title,
                    style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A date shown as a field, opening a picker. Shared by both forms so the
/// two cannot drift into different formats.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.date,
    required this.onTap,
    this.label = 'תאריך',
  });

  final DateTime date;
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(
          '${date.day}/${date.month}/${date.year}',
          style: AppText.body,
        ),
      ),
    );
  }
}
