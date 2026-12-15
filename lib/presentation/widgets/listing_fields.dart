import 'package:flutter/material.dart';

/// The fields every way of publishing a car asks for, shared so that a listing
/// made from the garage and one made from scratch say the same things.
///
/// They had drifted: the garage form took the area as free text, so its cars
/// carried areas the search filter does not know.
const listingAreas = [
  'תל אביב',
  'ירושלים',
  'חיפה',
  'ראשון לציון',
  'פתח תקווה',
  'באר שבע',
  'נתניה',
  'אשדוד',
  'רמת גן',
  'הרצליה',
  'אחר',
];

class AreaField extends StatelessWidget {
  const AreaField({super.key, required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        value: value,
        decoration: const InputDecoration(labelText: 'אזור'),
        items: [
          for (final a in listingAreas)
            DropdownMenuItem(value: a, child: Text(a)),
        ],
        onChanged: onChanged,
      );
}

/// Which owner is selling — "יד".
///
/// **Asked, never assumed.** The number is printed on the listing, coloured in
/// the comparison and used by the search filter, and no dataset the app reads
/// carries it. It used to be written as 1 for every car.
class HandField extends StatelessWidget {
  const HandField({super.key, required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  static const max = 10;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
        value: value,
        decoration: const InputDecoration(
          labelText: 'יד',
          helperText: 'כמה בעלים היו לרכב עד היום, כולל אתכם',
        ),
        items: [
          for (var h = 1; h <= max; h++)
            DropdownMenuItem(value: h, child: Text('יד $h')),
        ],
        onChanged: onChanged,
      );
}
