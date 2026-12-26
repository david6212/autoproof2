import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';
import '../../data/models/car_model.dart';
import 'action_row.dart';
import 'app_card.dart';
import 'service_file_row.dart';

/// What this listing does not say yet, each with the way to say it.
///
/// Read off the listing itself. Every line is something a buyer meets on the
/// page as a blank; nothing here is a score, and a full listing shows nothing.
class ListingGapsCard extends StatelessWidget {
  const ListingGapsCard({super.key, required this.car});
  final CarModel car;

  @override
  Widget build(BuildContext context) {
    void edit() => context.push('/seller/listing/edit');
    void listing() => context.go('/seller/listing');

    final rows = <Widget>[
      if (car.govCheckedAt == null)
        ActionRow(
          icon: Icons.fact_check_outlined,
          label: 'צרפו את נתוני מרשם הרכב',
          detail: 'במודעה עדיין אין תאריך בדיקה מול המרשם.',
          onTap: listing,
        ),
      if (!car.handStated)
        ActionRow(
          icon: Icons.people_outline,
          label: 'ציינו כמה ידיים היו לרכב',
          detail: 'קונים רואים כרגע "יד לא צוינה".',
          onTap: listing,
        ),
      if (car.description.trim().isEmpty)
        ActionRow(
          icon: Icons.notes_rounded,
          label: 'כתבו כמה מילים על הרכב',
          detail: 'מצב הרכב, מה הוחלף ומה כדאי לדעת.',
          onTap: edit,
        ),
      if (car.reasonForSelling.trim().isEmpty)
        ActionRow(
          icon: Icons.help_outline_rounded,
          label: 'כתבו למה אתם מוכרים',
          onTap: edit,
        ),
      if (car.serviceCount == 0)
        ServiceFileRow(car: car, detail: 'קונים יראו את התיעוד במודעה.'),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('מה אפשר להוסיף למודעה',
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: AppSpace.md),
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
